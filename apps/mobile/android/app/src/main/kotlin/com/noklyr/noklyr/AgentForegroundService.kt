package com.noklyr.noklyr

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat

/**
 * Keeps long-running Agent turns (remote LLM/MCP/SSH streams & local LLM
 * inference) alive while the user switches apps or locks the screen, displaying
 * a live silent progress notification with a Stop action, plus high-priority
 * interactive Accept/Deny notifications for tool approvals.
 */
class AgentForegroundService : Service() {
    companion object {
        const val CHANNEL_ID = "noklyr_agent_running"
        const val CHANNEL_NAME = "Exécutions Agent en cours"
        const val NOTIF_ID = 74101

        const val APPROVAL_CHANNEL_ID = "noklyr_agent_approvals"
        const val APPROVAL_CHANNEL_NAME = "Approbations Agent"
        const val APPROVAL_NOTIF_ID = 74103

        const val ACTION_START = "com.noklyr.app.agent.START"
        const val ACTION_UPDATE = "com.noklyr.app.agent.UPDATE"
        const val ACTION_STOP_FROM_NOTIF = "com.noklyr.app.agent.STOP_FROM_NOTIF"
        const val ACTION_APPROVE = "com.noklyr.app.agent.APPROVE"
        const val ACTION_DENY = "com.noklyr.app.agent.DENY"

        const val EXTRA_TITLE = "title"
        const val EXTRA_STATUS = "status"
        const val EXTRA_APPROVAL_MSG_ID = "approvalMsgId"

        private const val WAKE_LOCK_TIMEOUT_MS = 30L * 60L * 1000L

        @Volatile
        var isRunning: Boolean = false
            private set

        @Volatile
        var onStopRequested: (() -> Unit)? = null

        @Volatile
        var onApprovalDecision: ((String, Boolean) -> Unit)? = null

        fun startOrUpdate(context: Context, title: String, status: String) {
            val action = if (isRunning) ACTION_UPDATE else ACTION_START
            val intent = Intent(context, AgentForegroundService::class.java).apply {
                this.action = action
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_STATUS, status)
            }
            ContextCompat.startForegroundService(context, intent)
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, AgentForegroundService::class.java))
        }

        fun showApprovalNotification(
            context: Context,
            approvalMsgId: String,
            title: String,
            body: String,
        ) {
            ensureApprovalChannel(context)
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                ?: return

            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val openPending = PendingIntent.getActivity(
                context,
                104,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val approveIntent = Intent(context, AgentForegroundService::class.java).apply {
                action = ACTION_APPROVE
                putExtra(EXTRA_APPROVAL_MSG_ID, approvalMsgId)
            }
            val approvePending = PendingIntent.getForegroundService(
                context,
                102,
                approveIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val denyIntent = Intent(context, AgentForegroundService::class.java).apply {
                action = ACTION_DENY
                putExtra(EXTRA_APPROVAL_MSG_ID, approvalMsgId)
            }
            val denyPending = PendingIntent.getForegroundService(
                context,
                103,
                denyIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val notification = NotificationCompat.Builder(context, APPROVAL_CHANNEL_ID)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                .setAutoCancel(true)
                .setContentIntent(openPending)
                .addAction(0, "Accepter", approvePending)
                .addAction(0, "Refuser", denyPending)
                .build()

            try {
                nm.notify(APPROVAL_NOTIF_ID, notification)
            } catch (_: SecurityException) {
            }
        }

        fun cancelApprovalNotification(context: Context) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                ?: return
            nm.cancel(APPROVAL_NOTIF_ID)
        }

        private fun ensureApprovalChannel(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                ?: return
            if (nm.getNotificationChannel(APPROVAL_CHANNEL_ID) != null) return
            val channel = NotificationChannel(
                APPROVAL_CHANNEL_ID,
                APPROVAL_CHANNEL_NAME,
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Permet d'accepter ou de refuser une action d'outil depuis la notification."
            }
            nm.createNotificationChannel(channel)
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private var startedAtMs: Long = 0L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP_FROM_NOTIF -> {
                onStopRequested?.invoke()
                releaseWakeLock()
                isRunning = false
                ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
                stopSelf()
                return START_NOT_STICKY
            }

            ACTION_APPROVE, ACTION_DENY -> {
                val approved = intent.action == ACTION_APPROVE
                val approvalMsgId = intent.getStringExtra(EXTRA_APPROVAL_MSG_ID).orEmpty()
                cancelApprovalNotification(this)

                if (startedAtMs == 0L) {
                    startedAtMs = System.currentTimeMillis()
                }
                ensureChannel()
                acquireWakeLockIfNeeded()
                val statusMsg = if (approved) "Action acceptée · reprise…" else "Action refusée"
                val notification = buildNotification("Noklyr Agent", statusMsg)
                ServiceCompat.startForeground(
                    this,
                    NOTIF_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
                )
                val wasRunning = isRunning
                isRunning = true

                if (approvalMsgId.isNotEmpty()) {
                    onApprovalDecision?.invoke(approvalMsgId, approved)
                }

                if (!approved && !wasRunning) {
                    releaseWakeLock()
                    isRunning = false
                    ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
                    stopSelf()
                }
                return START_NOT_STICKY
            }

            else -> {
                val title = intent?.getStringExtra(EXTRA_TITLE)
                    ?.takeIf { it.isNotBlank() }
                    ?: "Noklyr Agent"
                val status = intent?.getStringExtra(EXTRA_STATUS)
                    ?.takeIf { it.isNotBlank() }
                    ?: "Réflexion en cours…"

                if (startedAtMs == 0L || intent?.action == ACTION_START) {
                    startedAtMs = System.currentTimeMillis()
                }

                ensureChannel()
                acquireWakeLockIfNeeded()
                val notification = buildNotification(title, status)

                ServiceCompat.startForeground(
                    this,
                    NOTIF_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
                )
                isRunning = true
            }
        }
        return START_NOT_STICKY
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        onStopRequested?.invoke()
        releaseWakeLock()
        isRunning = false
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        isRunning = false
        startedAtMs = 0L
        releaseWakeLock()
        super.onDestroy()
    }

    private fun acquireWakeLockIfNeeded() {
        val current = wakeLock
        if (current != null && current.isHeld) return
        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
        val lock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "noklyr:agent_run").apply {
            setReferenceCounted(false)
            acquire(WAKE_LOCK_TIMEOUT_MS)
        }
        wakeLock = lock
    }

    private fun releaseWakeLock() {
        val current = wakeLock ?: return
        try {
            if (current.isHeld) {
                current.release()
            }
        } catch (_: Exception) {
        } finally {
            wakeLock = null
        }
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (nm.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            CHANNEL_NAME,
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Maintient l'exécution de l'agent IA lorsque l'application est en arrière-plan."
            setShowBadge(false)
        }
        nm.createNotificationChannel(channel)
    }

    private fun buildNotification(title: String, status: String): Notification {
        val openAppIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPending = PendingIntent.getActivity(
            this,
            100,
            openAppIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val stopIntent = Intent(this, AgentForegroundService::class.java).apply {
            action = ACTION_STOP_FROM_NOTIF
        }
        val stopPending = PendingIntent.getService(
            this,
            101,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(status)
            .setStyle(NotificationCompat.BigTextStyle().bigText(status))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setWhen(startedAtMs)
            .setUsesChronometer(true)
            .setContentIntent(openPending)
            .addAction(0, "Stop", stopPending)
            .build()
    }
}
