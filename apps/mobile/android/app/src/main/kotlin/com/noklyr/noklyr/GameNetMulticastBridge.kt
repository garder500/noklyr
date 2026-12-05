package com.noklyr.noklyr

import android.content.Context
import android.net.wifi.WifiManager
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Multicast lock for the local multiplayer mDNS responder.
 *
 * Android's Wi-Fi stack drops inbound multicast frames unless a process holds a
 * WifiManager.MulticastLock; without it the DNS queries sent to 224.0.0.251
 * never reach the Dart socket bound on 5353, and `noklyr.local` never resolves.
 * The lock is reference-counted off in the bridge so acquire/release stay
 * idempotent from the Dart facade. Answers are always `{ok:true}` or
 * `{ok:false,code,message}`; nothing throws across the channel.
 */
class GameNetMulticastBridge(private val context: Context) {
    companion object {
        const val CHANNEL = "com.noklyr.app/game_net_multicast"
        private const val TAG = "NoklyrMdns"
        private const val LOCK_TAG = "noklyr-mdns"
        private const val MSG_UNAVAILABLE = "Le Wi-Fi n'est pas disponible sur ce téléphone."
        private const val MSG_DENIED = "Le multicast local a été refusé par le système."
    }

    private val wifiManager =
        context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
    private val held = AtomicBoolean(false)

    @Volatile private var lock: WifiManager.MulticastLock? = null

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        val reply = try {
            when (call.method) {
                "acquire" -> acquire()
                "release" -> release()
                else -> null
            }
        } catch (e: Exception) {
            Log.w(TAG, "${call.method} failed: ${e.message}")
            fail("multicast_unavailable", e.message ?: MSG_UNAVAILABLE)
        }
        if (reply == null) result.notImplemented() else result.success(reply)
    }

    private fun acquire(): Map<String, Any?> {
        if (held.get() && lock != null) return ok()
        val manager = wifiManager ?: return fail("multicast_unavailable", MSG_UNAVAILABLE)
        val acquired = try {
            manager.createMulticastLock(LOCK_TAG).apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (e: SecurityException) {
            Log.w(TAG, "acquire denied: ${e.message}")
            return fail("multicast_denied", MSG_DENIED)
        } catch (e: Exception) {
            Log.w(TAG, "acquire failed: ${e.message}")
            return fail("multicast_unavailable", e.message ?: MSG_UNAVAILABLE)
        }
        lock = acquired
        held.set(true)
        return ok()
    }

    private fun release(): Map<String, Any?> {
        val current = lock
        lock = null
        held.set(false)
        if (current == null) return ok()
        return try {
            if (current.isHeld) current.release()
            ok()
        } catch (e: Exception) {
            Log.w(TAG, "release failed: ${e.message}")
            fail("multicast_release_failed", e.message ?: "Libération du multicast impossible.")
        }
    }

    private fun ok(): Map<String, Any?> = mapOf("ok" to true)

    private fun fail(code: String, message: String): Map<String, Any?> =
        mapOf("ok" to false, "code" to code, "message" to message)
}
