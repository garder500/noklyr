package com.noklyr.noklyr

import android.Manifest
import android.annotation.SuppressLint
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.wifi.WifiManager
import android.net.wifi.WpsInfo
import android.net.wifi.p2p.WifiP2pConfig
import android.net.wifi.p2p.WifiP2pDevice
import android.net.wifi.p2p.WifiP2pGroup
import android.net.wifi.p2p.WifiP2pInfo
import android.net.wifi.p2p.WifiP2pManager
import android.os.Build
import android.os.Looper
import android.util.Log
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.coroutines.resume
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Wi-Fi Direct link layer for local multiplayer (option 3, no router): discovery
 * and group formation only. The Dart transport is the data plane, bound to the
 * group owner address returned here. Answers are always `{ok:true,...}` or
 * `{ok:false,code,message}`; nothing throws across the channel and a missing
 * WifiP2pManager degrades to `wifi_direct_unavailable`.
 */
class GameNetP2pBridge(
    private val context: Context,
    private val scope: CoroutineScope,
) {
    companion object {
        const val CHANNEL = "com.noklyr.app/game_net_p2p"
        private const val TAG = "NoklyrP2p"
        private const val DISCOVERY_TIMEOUT_MS = 10_000L
        private const val ACTION_TIMEOUT_MS = 12_000L
        private const val OWNER_TIMEOUT_MS = 15_000L
        private const val POLL_MS = 400L
        private const val GO_ADDRESS = "192.168.49.1"
        private const val MSG_UNAVAILABLE = "Wi-Fi Direct n'est pas disponible sur ce téléphone."
        private const val MSG_DENIED = "Autorisez l'accès aux appareils à proximité pour jouer."
        private const val MSG_BUSY = "Une opération Wi-Fi Direct est déjà en cours."
        private const val MSG_TIMEOUT = "Le réseau Wi-Fi Direct n'a pas répondu à temps."
    }

    private val manager: WifiP2pManager? =
        context.getSystemService(Context.WIFI_P2P_SERVICE) as? WifiP2pManager
    private val channel: WifiP2pManager.Channel? = try {
        manager?.initialize(context, Looper.getMainLooper(), null)
    } catch (e: Exception) {
        Log.w(TAG, "initialize failed: ${e.message}")
        null
    }
    private val featurePresent =
        context.packageManager.hasSystemFeature(PackageManager.FEATURE_WIFI_DIRECT)
    private val busy = AtomicBoolean(false)
    private val wifiManager = context.getSystemService(Context.WIFI_SERVICE) as? WifiManager
    @Volatile private var p2pState: Boolean? = null
    @Volatile private var peersSnapshot: List<WifiP2pDevice> = emptyList()
    @Volatile private var peersUpdatedAt: Long = 0L
    @Volatile private var selfDevice: WifiP2pDevice? = null

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(receiverContext: Context?, intent: Intent?) {
            when (intent?.action) {
                WifiP2pManager.WIFI_P2P_STATE_CHANGED_ACTION ->
                    p2pState = intent?.getIntExtra(WifiP2pManager.EXTRA_WIFI_STATE, -1) ==
                        WifiP2pManager.WIFI_P2P_STATE_ENABLED
                WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION -> requestPeers()
                // Group owner info is polled on demand by groupOwnerAddress().
                WifiP2pManager.WIFI_P2P_THIS_DEVICE_CHANGED_ACTION ->
                    selfDevice = intent?.parcelableDevice()
            }
        }
    }

    init {
        if (featurePresent && manager != null && channel != null) {
            val filter = IntentFilter(WifiP2pManager.WIFI_P2P_STATE_CHANGED_ACTION).apply {
                addAction(WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION)
                addAction(WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION)
                addAction(WifiP2pManager.WIFI_P2P_THIS_DEVICE_CHANGED_ACTION)
            }
            try {
                ContextCompat.registerReceiver(context, receiver, filter, ContextCompat.RECEIVER_NOT_EXPORTED)
            } catch (e: Exception) {
                Log.w(TAG, "receiver registration failed: ${e.message}")
            }
        }
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        scope.launch {
            val payload = try {
                when (call.method) {
                    "available" -> available()
                    "createGroup" -> exclusive { createGroup() }
                    "removeGroup" -> exclusive { removeGroup() }
                    "discoverPeers" -> exclusive { discoverPeers() }
                    "connect" -> exclusive { connect(call.argument<String>("address")?.trim().orEmpty()) }
                    "groupOwnerAddress" -> groupOwnerAddress()
                    else -> null
                }
            } catch (e: Exception) {
                Log.w(TAG, "${call.method} failed: ${e.message}")
                fail("wifi_direct_unavailable", e.message ?: MSG_UNAVAILABLE)
            }
            withContext(Dispatchers.Main) { if (payload == null) result.notImplemented() else result.success(payload) }
        }
    }

    /** Static probe used by the UI to grey the Wi-Fi Direct choice out. */
    private fun available(): Map<String, Any?> {
        val supported = featurePresent && manager != null && channel != null
        return ok("supported" to supported, "wifiP2pEnabled" to (supported && p2pEnabled()), "permissionsGranted" to permissionsGranted())
    }

    private suspend fun createGroup(): Map<String, Any?> {
        guard()?.let { return it }
        val mgr = manager ?: return fail("wifi_direct_unavailable", MSG_UNAVAILABLE)
        val result = action { ch, listener -> mgr.createGroup(ch, listener) }
        if (result["ok"] != true) return result
        val info = readConnectionInfo()
        val group = readGroupInfo()
        val isOwner = info?.isGroupOwner ?: group?.isGroupOwner ?: true
        val address = info?.groupOwnerAddress?.hostAddress ?: group?.owner?.deviceAddress
            ?: if (isOwner) GO_ADDRESS else null
        if (isOwner && address == null) return fail("wifi_direct_unavailable", MSG_UNAVAILABLE)
        return ok("groupOwnerAddress" to address, "isGroupOwner" to isOwner, "ssid" to group?.networkName,
            "passphrase" to group?.passphrase, "deviceAddress" to (selfDevice?.deviceAddress ?: group?.owner?.deviceAddress))
    }

    private suspend fun removeGroup(): Map<String, Any?> {
        val mgr = manager ?: return fail("wifi_direct_unavailable", MSG_UNAVAILABLE)
        val result = action { ch, listener -> mgr.removeGroup(ch, listener) }
        peersSnapshot = emptyList(); peersUpdatedAt = 0L
        return if (result["ok"] == true) ok() else result
    }

    private suspend fun discoverPeers(): Map<String, Any?> {
        guard()?.let { return it }
        val mgr = manager ?: return fail("wifi_direct_unavailable", MSG_UNAVAILABLE)
        val startedAt = System.currentTimeMillis()
        val result = action(DISCOVERY_TIMEOUT_MS) { ch, listener -> mgr.discoverPeers(ch, listener) }
        if (result["ok"] != true) return result
        val deadline = System.currentTimeMillis() + DISCOVERY_TIMEOUT_MS
        while (System.currentTimeMillis() < deadline && peersUpdatedAt < startedAt) delay(POLL_MS)
        val peers = peersSnapshot.map { d -> mapOf("name" to (d.deviceName ?: ""), "address" to (d.deviceAddress ?: ""), "status" to statusName(d.status)) }
        return ok("peers" to peers, "timedOut" to (peersUpdatedAt < startedAt))
    }

    private suspend fun connect(address: String): Map<String, Any?> {
        if (address.isEmpty()) return fail("wifi_direct_unavailable", "Adresse de l'appareil manquante.")
        guard()?.let { return it }
        val mgr = manager ?: return fail("wifi_direct_unavailable", MSG_UNAVAILABLE)
        val config = WifiP2pConfig().apply {
            deviceAddress = address
            wps.setup = WpsInfo.PBC // WPS push-button, present on every P2P build
            groupOwnerIntent = 0 // this phone joins as a client
        }
        val result = action(OWNER_TIMEOUT_MS) { ch, listener -> mgr.connect(ch, config, listener) }
        return if (result["ok"] == true) ok("address" to address) else result
    }

    private suspend fun groupOwnerAddress(): Map<String, Any?> {
        guard()?.let { return it }
        val deadline = System.currentTimeMillis() + OWNER_TIMEOUT_MS
        var last: WifiP2pInfo? = null
        while (System.currentTimeMillis() < deadline) {
            val info = readConnectionInfo()
            if (info != null) {
                last = info; val address = info.groupOwnerAddress?.hostAddress
                if (info.groupFormed && address != null) {
                    return ok("groupOwnerAddress" to address, "isGroupOwner" to info.isGroupOwner, "groupFormed" to true)
                }
            }
            delay(POLL_MS)
        }
        if (last?.groupFormed == true && last.isGroupOwner) return ok("groupOwnerAddress" to GO_ADDRESS, "isGroupOwner" to true, "groupFormed" to true)
        return fail("wifi_direct_timeout", MSG_TIMEOUT)
    }

    // ----------------------------------------------------------------- utils
    private fun guard(): Map<String, Any?>? {
        val mgr = manager
        if (!featurePresent || mgr == null || channel == null) return fail("wifi_direct_unavailable", MSG_UNAVAILABLE)
        if (!permissionsGranted()) return fail("wifi_direct_denied", MSG_DENIED)
        if (!p2pEnabled()) return fail("wifi_direct_unavailable", "Activez le Wi-Fi pour jouer sans routeur.")
        return null
    }

    private fun p2pEnabled(): Boolean = p2pState ?: (wifiManager?.isWifiEnabled == true)

    private suspend fun exclusive(block: suspend () -> Map<String, Any?>): Map<String, Any?> {
        if (!busy.compareAndSet(false, true)) return fail("wifi_direct_busy", MSG_BUSY)
        return try { block() } finally { busy.set(false) }
    }

    private suspend fun action(timeoutMs: Long = ACTION_TIMEOUT_MS, call: (WifiP2pManager.Channel, WifiP2pManager.ActionListener) -> Unit): Map<String, Any?> {
        val ch = channel ?: return fail("wifi_direct_unavailable", MSG_UNAVAILABLE)
        val outcome = withContext(Dispatchers.Main) {
            withTimeoutOrNull(timeoutMs) {
                suspendCancellableCoroutine { continuation ->
                    val listener = object : WifiP2pManager.ActionListener {
                        override fun onSuccess() { if (continuation.isActive) continuation.resume(ok()) }
                        override fun onFailure(reason: Int) {
                            if (continuation.isActive) continuation.resume(failure(reason))
                        }
                    }
                    try {
                        call(ch, listener)
                    } catch (e: SecurityException) {
                        if (continuation.isActive) continuation.resume(fail("wifi_direct_denied", MSG_DENIED))
                    } catch (e: Exception) {
                        if (continuation.isActive) continuation.resume(fail("wifi_direct_unavailable", e.message ?: MSG_UNAVAILABLE))
                    }
                }
            }
        }
        return outcome ?: fail("wifi_direct_timeout", MSG_TIMEOUT)
    }

    private suspend fun readConnectionInfo(timeoutMs: Long = 2_000L): WifiP2pInfo? =
        readInfo(timeoutMs) { ch, deliver -> manager?.requestConnectionInfo(ch) { deliver(it) } }

    private suspend fun readGroupInfo(timeoutMs: Long = 1_500L): WifiP2pGroup? = readInfo(timeoutMs) { ch, deliver -> manager?.requestGroupInfo(ch) { deliver(it) } }

    private suspend fun <T> readInfo(timeoutMs: Long, call: (WifiP2pManager.Channel, (T) -> Unit) -> Unit): T? {
        val ch = channel ?: return null
        return withContext(Dispatchers.Main) {
            withTimeoutOrNull(timeoutMs) {
                suspendCancellableCoroutine { continuation ->
                    try { call(ch) { value -> if (continuation.isActive) continuation.resume(value) } }
                    catch (e: Exception) { continuation.cancel() }
                }
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun requestPeers() {
        val ch = channel ?: return
        val mgr = manager ?: return
        if (!permissionsGranted()) return
        try {
            mgr.requestPeers(ch) { peers ->
                peersSnapshot = peers?.deviceList?.toList().orEmpty()
                peersUpdatedAt = System.currentTimeMillis()
            }
        } catch (e: Exception) {
            Log.w(TAG, "requestPeers failed: ${e.message}")
        }
    }

    private fun permissionsGranted(): Boolean {
        val required = if (Build.VERSION.SDK_INT >= 33) Manifest.permission.NEARBY_WIFI_DEVICES
        else Manifest.permission.ACCESS_FINE_LOCATION
        return ContextCompat.checkSelfPermission(context, required) == PackageManager.PERMISSION_GRANTED
    }

    private fun statusName(status: Int): String = when (status) {
        WifiP2pDevice.AVAILABLE -> "available"; WifiP2pDevice.INVITED -> "invited"
        WifiP2pDevice.CONNECTED -> "connected"; WifiP2pDevice.FAILED -> "failed"
        WifiP2pDevice.UNAVAILABLE -> "unavailable"; else -> "unknown"
    }

    private fun failure(reason: Int): Map<String, Any?> = when (reason) {
        WifiP2pManager.BUSY -> fail("wifi_direct_busy", MSG_BUSY)
        WifiP2pManager.P2P_UNSUPPORTED -> fail("wifi_direct_unavailable", MSG_UNAVAILABLE)
        else -> fail("wifi_direct_unavailable", "Wi-Fi Direct a refusé l'opération ($reason).")
    }

    private fun Intent.parcelableDevice(): WifiP2pDevice? =
        if (Build.VERSION.SDK_INT >= 33) {
            getParcelableExtra(WifiP2pManager.EXTRA_WIFI_P2P_DEVICE, WifiP2pDevice::class.java)
        } else {
            @Suppress("DEPRECATION") getParcelableExtra(WifiP2pManager.EXTRA_WIFI_P2P_DEVICE)
        }

    private fun ok(vararg fields: Pair<String, Any?>): Map<String, Any?> = mapOf("ok" to true) + fields.toMap()

    private fun fail(code: String, message: String): Map<String, Any?> =
        mapOf("ok" to false, "code" to code, "message" to message)
}
