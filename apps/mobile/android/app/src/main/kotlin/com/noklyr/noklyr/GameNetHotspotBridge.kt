package com.noklyr.noklyr

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address
import java.net.NetworkInterface
import java.util.Collections
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.coroutines.resume
import kotlinx.coroutines.CancellableContinuation
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Point d'accès local du multijoueur « sans app » : `startLocalOnlyHotspot`,
 * sans partage de données mobiles (aucun accès Internet aux invités).
 *
 * MUTUELLEMENT EXCLUSIF avec Wi-Fi Direct (`GameNetP2pBridge`) : même radio,
 * un seul réseau à la fois. Ce mode-ci n'a besoin d'AUCUNE API Wi-Fi Direct et
 * ne dépend d'aucun routeur ; les invités se connectent au SSID puis ouvrent
 * l'URL servie par le transport Dart (`LanGameTransport`).
 *
 * Canal `com.noklyr.app/game_net_hotspot` :
 * `available` → `{ok, supported, locationGranted}` ;
 * `start` → `{ok, ssid, password, ip}` ; `stop` → `{ok}`.
 * Jamais d'exception nue : `{ok:false, code, message}` en français, avec
 * `hotspot_unavailable`, `hotspot_denied`, `hotspot_busy`, `hotspot_timeout`
 * ou `hotspot_no_ip`.
 */
class GameNetHotspotBridge(context: Context, private val scope: CoroutineScope) {
    private val appContext = context.applicationContext
    private val wifiManager = appContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
    private val mainHandler = Handler(Looper.getMainLooper())
    private val busy = AtomicBoolean(false)

    @Volatile private var reservation: WifiManager.LocalOnlyHotspotReservation? = null

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        scope.launch {
            val payload = try {
                when (call.method) {
                    "available" -> ok("supported" to supported(), "locationGranted" to locationGranted())
                    "start" -> start()
                    "stop" -> { stopReservation(); ok() }
                    else -> null
                }
            } catch (e: SecurityException) {
                Log.w(TAG, "${call.method} refusé: ${e.message}")
                fail("hotspot_denied", MSG_DENIED)
            } catch (e: Exception) {
                Log.w(TAG, "${call.method} échoué: ${e.message}")
                fail("hotspot_unavailable", MSG_UNAVAILABLE)
            }
            withContext(Dispatchers.Main) {
                if (payload == null) result.notImplemented() else result.success(payload)
            }
        }
    }

    @SuppressLint("MissingPermission")
    private suspend fun start(): Map<String, Any?> {
        if (!supported()) return fail("hotspot_unavailable", MSG_UNAVAILABLE)
        // Android gate les API Wi-Fi derrière la localisation ; sur API 33+ la
        // permission NEARBY_WIFI_DEVICES suffit parfois. On TENTE donc d'abord,
        // et on ne refuse qu'après un refus explicite de la plateforme.
        if (!busy.compareAndSet(false, true)) return fail("hotspot_busy", MSG_BUSY)
        try {
            stopReservation()
            val before = withContext(Dispatchers.IO) { snapshotSiteLocalIpv4s() }
            val begun = beginHotspot()
            begun.failure?.let { return it }
            reservation = begun.reservation
            if (begun.ssid.isBlank()) {
                stopReservation()
                return fail("hotspot_unavailable", MSG_NO_NAME)
            }
            val ip = awaitAccessPointAddress(before)
            if (ip == null) {
                stopReservation()
                return fail("hotspot_no_ip", MSG_NO_IP)
            }
            Log.i(TAG, "AP démarré ssid=${begun.ssid} ip=$ip")
            return ok("ssid" to begun.ssid, "password" to begun.passphrase, "ip" to ip)
        } catch (denied: SecurityException) {
            return fail("hotspot_denied", MSG_DENIED)
        } finally {
            busy.set(false)
        }
    }

    private fun stopReservation() {
        val current = reservation ?: return
        reservation = null
        try { current.close() } catch (e: Exception) { Log.w(TAG, "fermeture: ${e.message}") }
    }

    private fun supported(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && wifiManager != null &&
            appContext.packageManager.hasSystemFeature(PackageManager.FEATURE_WIFI)

    private fun locationGranted(): Boolean =
        (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(appContext, Manifest.permission.NEARBY_WIFI_DEVICES) ==
            PackageManager.PERMISSION_GRANTED) ||
            ContextCompat.checkSelfPermission(appContext, Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED

    /**
     * Démarre le point d'accès et attend son SSID/clé sous 15 s. La réservation
     * porte la configuration (nom/clé) et sert aussi à fermer le réseau.
     */
    @SuppressLint("MissingPermission")
    private suspend fun beginHotspot(): HotspotStart {
        val manager = wifiManager
            ?: return HotspotStart(failure = fail("hotspot_unavailable", MSG_UNAVAILABLE))
        val starter = Starter()
        val outcome = withContext(Dispatchers.Main) {
            withTimeoutOrNull(START_TIMEOUT_MS) {
                suspendCancellableCoroutine<HotspotStart> { continuation ->
                    starter.attach(continuation, mainHandler)
                    val callback = HotspotCallback(starter)
                    try {
                        manager.startLocalOnlyHotspot(callback, mainHandler)
                    } catch (e: SecurityException) {
                        starter.finish(HotspotStart(failure = fail("hotspot_denied", MSG_DENIED)))
                    } catch (e: IllegalStateException) {
                        starter.finish(HotspotStart(failure = fail("hotspot_busy", MSG_BUSY)))
                    } catch (e: Exception) {
                        Log.w(TAG, "startLocalOnlyHotspot: ${e.message}")
                        starter.finish(HotspotStart(failure = fail("hotspot_unavailable", MSG_UNAVAILABLE)))
                    }
                }
            }
        }
        if (outcome == null) {
            starter.abort() // un rappel tardif fermerait sinon la réservation
            return HotspotStart(failure = fail("hotspot_timeout", MSG_TIMEOUT))
        }
        return outcome
    }

    /**
     * L'API n'expose pas l'IP du point d'accès : on compare les IP site-local
     * avant/après démarrage pour capturer l'interface AP (`swlan0`, `ap0`,
     * `wlan*`, `10.x` ou `192.168.x`) sans jamais retomber sur le Wi-Fi maison
     * préexistant.
     */
    private suspend fun awaitAccessPointAddress(before: Set<Pair<String, String>>): String? {
        val startMs = System.currentTimeMillis()
        val deadline = startMs + IP_TIMEOUT_MS
        while (true) {
            val now = System.currentTimeMillis()
            if (now > deadline) break
            val allowFallback = (now - startMs) >= FALLBACK_AFTER_MS
            val found = withContext(Dispatchers.IO) { accessPointAddress(before, allowFallback) }
            if (found != null) return found
            delay(IP_POLL_MS)
        }
        return null
    }

    private fun snapshotSiteLocalIpv4s(): Set<Pair<String, String>> =
        siteLocalIpv4s().toSet()

    private fun siteLocalIpv4s(): List<Pair<String, String>> {
        val interfaces = try {
            Collections.list(NetworkInterface.getNetworkInterfaces())
        } catch (e: Exception) {
            Log.w(TAG, "interfaces: ${e.message}")
            return emptyList()
        }
        val entries = mutableListOf<Pair<String, String>>()
        for (nic in interfaces) {
            if (!nic.isUp || nic.isLoopback) continue
            val name = nic.name.lowercase()
            if (EXCLUDED_NIC_PREFIXES.any { name.startsWith(it) }) continue
            for (address in Collections.list(nic.inetAddresses)) {
                if (address !is Inet4Address || address.isLoopbackAddress) continue
                if (!address.isSiteLocalAddress) continue
                val ip = address.hostAddress ?: continue
                entries += name to ip
            }
        }
        return entries
    }

    private fun accessPointAddress(
        before: Set<Pair<String, String>>,
        allowFallback: Boolean,
    ): String? {
        val candidates = mutableListOf<Pair<Int, String>>()
        for ((name, ip) in siteLocalIpv4s()) {
            val isApNic = name.startsWith("swlan") || name.startsWith("ap") ||
                name.startsWith("softap") || (name.startsWith("wlan") && name != "wlan0")
            val isNew = (name to ip) !in before
            val priority = when {
                isNew && isApNic -> 0
                isNew && name.startsWith("wlan") -> 1
                isNew -> 2
                allowFallback && isApNic -> 3
                allowFallback && name == "wlan0" &&
                    (ip.startsWith("192.168.43.") || ip.startsWith("192.168.49.")) -> 4
                else -> null
            }
            if (priority != null) candidates += priority to ip
        }
        return candidates.minByOrNull { it.first }?.second
    }
}

private const val TAG = "NoklyrHotspot"
private const val START_TIMEOUT_MS = 15_000L
private const val IP_TIMEOUT_MS = 5_000L
private const val FALLBACK_AFTER_MS = 2_000L
private const val IP_POLL_MS = 250L
private const val CONFIG_GRACE_MS = 1_200L
private val EXCLUDED_NIC_PREFIXES = listOf("tun", "tap", "rmnet", "ccmni", "v4-", "dummy", "p2p", "docker", "lo")
private const val MSG_UNAVAILABLE = "Le point d'accès local n'est pas disponible sur ce téléphone."
private const val MSG_DENIED =
    "Android exige la permission de localisation pour créer un point d'accès Wi-Fi (Noklyr ne lit jamais ta position). Autorise-la puis réessaie."
private const val MSG_BUSY = "Un autre partage Wi-Fi est déjà actif. Coupez-le puis réessayez."
private const val MSG_TIMEOUT = "Le point d'accès local n'a pas démarré à temps."
private const val MSG_NO_IP = "Le point d'accès est actif mais son adresse reste introuvable."
private const val MSG_NO_NAME = "Le point d'accès n'a pas annoncé de nom réseau."
private const val MSG_STOPPED = "Le point d'accès s'est arrêté avant l'ouverture du jeu."

private fun ok(vararg fields: Pair<String, Any?>): Map<String, Any?> = mapOf("ok" to true) + fields.toMap()

private fun fail(code: String, message: String): Map<String, Any?> =
    mapOf("ok" to false, "code" to code, "message" to message)

private fun reasonFailure(reason: Int): Map<String, Any?> = when (reason) {
    WifiManager.LocalOnlyHotspotCallback.ERROR_NO_CHANNEL,
    WifiManager.LocalOnlyHotspotCallback.ERROR_INCOMPATIBLE_MODE -> fail("hotspot_busy", MSG_BUSY)
    WifiManager.LocalOnlyHotspotCallback.ERROR_TETHERING_DISALLOWED ->
        fail("hotspot_unavailable", "Le partage de connexion est bloqué sur cet appareil.")
    else -> fail("hotspot_unavailable", MSG_UNAVAILABLE)
}

/** Résultat interne : la réservation est gardée pour pouvoir la fermer. */
private class HotspotStart(
    val reservation: WifiManager.LocalOnlyHotspotReservation? = null,
    val ssid: String = "", val passphrase: String = "", val failure: Map<String, Any?>? = null,
)

/** Aiguille les rappels système vers la coroutine, y compris après timeout. */
private class Starter {
    private var continuation: CancellableContinuation<HotspotStart>? = null
    private var handler: Handler? = null
    private var reservation: WifiManager.LocalOnlyHotspotReservation? = null
    private var ssid = ""
    private var passphrase = ""
    private var grace: Runnable? = null
    private var settled = false

    fun attach(cont: CancellableContinuation<HotspotStart>, mainHandler: Handler) {
        continuation = cont; handler = mainHandler
        cont.invokeOnCancellation { abort() }
    }

    fun adopt(joined: WifiManager.LocalOnlyHotspotReservation) {
        if (settled) { runCatching { joined.close() }; return }
        reservation = joined
        if (ssid.isEmpty()) {
            if (Build.VERSION.SDK_INT >= 30) {
                val config = joined.softApConfiguration // API 30+ : SSID/clé à jour
                ssid = config.ssid.orEmpty()
                passphrase = config.passphrase.orEmpty()
            } else {
                @Suppress("DEPRECATION") val config = joined.wifiConfiguration
                ssid = unquote(config?.SSID.orEmpty())
                passphrase = config?.preSharedKey.orEmpty()
            }
        }
        maybeComplete()
    }

    fun finish(value: HotspotStart) {
        if (settled) { value.reservation?.let { runCatching { it.close() } }; return }
        settled = true
        grace?.let { handler?.removeCallbacks(it) }; grace = null
        val cont = continuation; continuation = null
        if (cont != null && cont.isActive) cont.resume(value) else value.reservation?.let { runCatching { it.close() } }
    }

    fun abort() {
        settled = true
        grace?.let { handler?.removeCallbacks(it) }; grace = null
        reservation?.let { runCatching { it.close() } }; reservation = null
    }

    private fun maybeComplete() {
        if (settled) return
        val current = reservation ?: return
        if (ssid.isNotEmpty()) { finish(HotspotStart(current, ssid, passphrase)); return }
        if (grace != null) return
        val h = handler ?: return
        val runnable = Runnable { finish(HotspotStart(current, ssid, passphrase)) }
        grace = runnable
        h.postDelayed(runnable, CONFIG_GRACE_MS) // la config peut suivre la réservation
    }

    private fun unquote(raw: String): String = raw.removePrefix("\"").removeSuffix("\"").trim()
}

private class HotspotCallback(private val starter: Starter) :
    WifiManager.LocalOnlyHotspotCallback() {
    override fun onStarted(reservation: WifiManager.LocalOnlyHotspotReservation) = starter.adopt(reservation)

    override fun onFailed(reason: Int) = starter.finish(HotspotStart(failure = reasonFailure(reason)))

    override fun onStopped() =
        starter.finish(HotspotStart(failure = fail("hotspot_unavailable", MSG_STOPPED)))
}
