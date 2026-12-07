package com.noklyr.noklyr

import android.app.Activity
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.google.android.play.core.appupdate.AppUpdateInfo
import com.google.android.play.core.appupdate.AppUpdateManager
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.appupdate.AppUpdateOptions
import com.google.android.play.core.install.InstallState
import com.google.android.play.core.install.InstallStateUpdatedListener
import com.google.android.play.core.install.model.AppUpdateType
import com.google.android.play.core.install.model.InstallStatus
import com.google.android.play.core.install.model.UpdateAvailability
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Bridges Google Play In-App Updates (`com.google.android.play:app-update`) to
 * Dart over `com.noklyr.app/app_update`.
 */
class AppUpdateBridge(
    private val activity: Activity,
    private val channel: MethodChannel,
) {
    companion object {
        const val REQ_IN_APP_UPDATE = 4112
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val appUpdateManager: AppUpdateManager =
        AppUpdateManagerFactory.create(activity.applicationContext)

    private var latestInfo: AppUpdateInfo? = null
    private var pendingFlowResult: MethodChannel.Result? = null
    private var listenerRegistered = false
    private var disposed = false

    private val installListener = InstallStateUpdatedListener { state: InstallState ->
        if (disposed) return@InstallStateUpdatedListener
        val status = when (state.installStatus()) {
            InstallStatus.DOWNLOADING -> "downloading"
            InstallStatus.DOWNLOADED -> "downloaded"
            InstallStatus.INSTALLING -> "installing"
            InstallStatus.INSTALLED -> "installed"
            InstallStatus.FAILED -> "failed"
            InstallStatus.CANCELED -> "canceled"
            InstallStatus.PENDING -> "pending"
            else -> "unknown"
        }
        val payload = mapOf(
            "status" to status,
            "bytesDownloaded" to state.bytesDownloaded(),
            "totalBytesToDownload" to state.totalBytesToDownload(),
            "installErrorCode" to state.installErrorCode(),
        )
        mainHandler.post {
            if (!disposed) {
                channel.invokeMethod("onInstallState", payload)
            }
        }
        if (status == "installed" || status == "failed" || status == "canceled") {
            unregisterListener()
        }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            onMethodCall(call, result)
        }
    }

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (disposed) {
            result.error("DISPOSED", "AppUpdateBridge disposed", null)
            return
        }
        when (call.method) {
            "getAppVersion" -> handleGetAppVersion(result)
            "checkUpdate" -> handleCheckUpdate(result)
            "startUpdate" -> handleStartUpdate(call, result)
            "completeUpdate" -> handleCompleteUpdate(result)
            else -> result.notImplemented()
        }
    }

    private fun handleGetAppVersion(result: MethodChannel.Result) {
        try {
            val pm = activity.packageManager
            val pkgInfo: PackageInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getPackageInfo(
                    activity.packageName,
                    PackageManager.PackageInfoFlags.of(0),
                )
            } else {
                @Suppress("DEPRECATION")
                pm.getPackageInfo(activity.packageName, 0)
            }
            val versionCode: Long = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                pkgInfo.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                pkgInfo.versionCode.toLong()
            }
            result.success(
                mapOf(
                    "versionName" to (pkgInfo.versionName ?: ""),
                    "versionCode" to versionCode,
                ),
            )
        } catch (e: Exception) {
            result.error("VERSION_ERROR", e.message ?: "Unable to read package info", null)
        }
    }

    private fun handleCheckUpdate(result: MethodChannel.Result) {
        appUpdateManager.appUpdateInfo
            .addOnSuccessListener { info ->
                if (disposed) return@addOnSuccessListener
                latestInfo = info
                result.success(
                    mapOf(
                        "supported" to true,
                        "available" to (info.updateAvailability() == UpdateAvailability.UPDATE_AVAILABLE),
                        "downloaded" to (info.installStatus() == InstallStatus.DOWNLOADED),
                        "inProgress" to (info.updateAvailability() == UpdateAvailability.DEVELOPER_TRIGGERED_UPDATE_IN_PROGRESS),
                        "availableVersionCode" to info.availableVersionCode(),
                        "flexibleAllowed" to info.isUpdateTypeAllowed(AppUpdateType.FLEXIBLE),
                        "immediateAllowed" to info.isUpdateTypeAllowed(AppUpdateType.IMMEDIATE),
                        "updatePriority" to info.updatePriority(),
                        "stalenessDays" to info.clientVersionStalenessDays(),
                    ),
                )
            }
            .addOnFailureListener { exc ->
                if (disposed) return@addOnFailureListener
                // Sideloaded / debug builds or devices without Play Store fail gracefully here.
                result.success(
                    mapOf(
                        "supported" to false,
                        "available" to false,
                        "downloaded" to false,
                        "error" to (exc.message ?: exc.javaClass.simpleName),
                    ),
                )
            }
    }

    private fun handleStartUpdate(call: MethodCall, result: MethodChannel.Result) {
        if (pendingFlowResult != null) {
            result.error("IN_PROGRESS", "An update prompt is already active", null)
            return
        }
        val mode = call.argument<String>("mode")?.lowercase() ?: "flexible"
        appUpdateManager.appUpdateInfo
            .addOnSuccessListener { info ->
                if (disposed) return@addOnSuccessListener
                latestInfo = info
                val type = when {
                    mode == "immediate" && info.isUpdateTypeAllowed(AppUpdateType.IMMEDIATE) ->
                        AppUpdateType.IMMEDIATE
                    info.isUpdateTypeAllowed(AppUpdateType.FLEXIBLE) ->
                        AppUpdateType.FLEXIBLE
                    info.isUpdateTypeAllowed(AppUpdateType.IMMEDIATE) ->
                        AppUpdateType.IMMEDIATE
                    else -> {
                        result.error("NOT_ALLOWED", "Update type not allowed by Play Store", null)
                        return@addOnSuccessListener
                    }
                }
                if (type == AppUpdateType.FLEXIBLE) {
                    registerListener()
                }
                pendingFlowResult = result
                try {
                    val options = AppUpdateOptions.defaultOptions(type)
                    @Suppress("DEPRECATION")
                    val started = appUpdateManager.startUpdateFlowForResult(
                        info,
                        activity,
                        options,
                        REQ_IN_APP_UPDATE,
                    )
                    if (!started) {
                        pendingFlowResult = null
                        unregisterListener()
                        result.success(false)
                    }
                } catch (e: Exception) {
                    pendingFlowResult = null
                    unregisterListener()
                    result.error("START_FAILED", e.message ?: "Failed to start update flow", null)
                }
            }
            .addOnFailureListener { exc ->
                if (disposed) return@addOnFailureListener
                result.error("UNSUPPORTED", exc.message ?: exc.javaClass.simpleName, null)
            }
    }

    private fun handleCompleteUpdate(result: MethodChannel.Result) {
        appUpdateManager.completeUpdate()
            .addOnSuccessListener {
                if (!disposed) result.success(true)
            }
            .addOnFailureListener { exc ->
                if (!disposed) {
                    result.error("UPDATE_FAILED", exc.message ?: exc.javaClass.simpleName, null)
                }
            }
    }

    fun onResume() {
        if (disposed) return
        appUpdateManager.appUpdateInfo.addOnSuccessListener { info ->
            if (disposed) return@addOnSuccessListener
            latestInfo = info
            if (info.installStatus() == InstallStatus.DOWNLOADED) {
                mainHandler.post {
                    if (!disposed) {
                        channel.invokeMethod("onInstallState", mapOf("status" to "downloaded"))
                    }
                }
            }
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != REQ_IN_APP_UPDATE) return false
        val pending = pendingFlowResult
        pendingFlowResult = null
        val ok = resultCode == Activity.RESULT_OK
        if (resultCode == Activity.RESULT_CANCELED) {
            unregisterListener()
            mainHandler.post {
                if (!disposed) {
                    channel.invokeMethod("onInstallState", mapOf("status" to "canceled"))
                }
            }
        }
        pending?.success(ok)
        return true
    }

    private fun registerListener() {
        if (!listenerRegistered && !disposed) {
            appUpdateManager.registerListener(installListener)
            listenerRegistered = true
        }
    }

    private fun unregisterListener() {
        if (listenerRegistered) {
            try {
                appUpdateManager.unregisterListener(installListener)
            } catch (_: Exception) {
            }
            listenerRegistered = false
        }
    }

    fun dispose() {
        if (disposed) return
        disposed = true
        unregisterListener()
        pendingFlowResult = null
        channel.setMethodCallHandler(null)
    }
}
