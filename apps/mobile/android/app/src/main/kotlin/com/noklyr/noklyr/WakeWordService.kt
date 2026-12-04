package com.noklyr.noklyr

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import java.io.ByteArrayOutputStream
import java.io.File
import java.text.Normalizer
import kotlin.coroutines.resume
import kotlin.math.min
import kotlin.math.sqrt
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Opt-in foreground microphone service that listens for a user-configured wake
 * phrase (default "Hey Noklyr") while active and opens Noklyr's Agent tab.
 */
class WakeWordService : Service() {
    companion object {
        private const val TAG = "NoklyrWakeWord"
        private const val PREFS_NAME = "noklyr_wake_word"
        private const val KEY_ENABLED = "enabled"
        private const val KEY_PHRASE = "phrase"
        private const val KEY_LOCALE = "locale"
        const val DEFAULT_PHRASE = "Hey Noklyr"
        const val DEFAULT_LOCALE = "fr-FR"

        const val CHANNEL_ID = "noklyr_wake_word"
        const val CHANNEL_NAME = "Écoute Wake Word (« Hey … »)"
        const val NOTIF_ID = 74104

        const val TRIGGER_CHANNEL_ID = "noklyr_wake_triggers"
        const val TRIGGER_CHANNEL_NAME = "Déclenchements Wake Word"
        const val TRIGGER_NOTIF_ID = 74105

        const val ACTION_START = "com.noklyr.app.wake.START"
        const val ACTION_STOP = "com.noklyr.app.wake.STOP"
        const val ACTION_UPDATE_PHRASE = "com.noklyr.app.wake.UPDATE_PHRASE"
        const val ACTION_PAUSE = "com.noklyr.app.wake.PAUSE"
        const val ACTION_RESUME = "com.noklyr.app.wake.RESUME"

        private const val RATE = 16000
        private const val FRAME = 320 // 20 ms @ 16 kHz

        @Volatile
        var isRunning: Boolean = false
            private set

        @Volatile
        var isPaused: Boolean = false
            private set

        @Volatile
        var onWakeDetected: ((String, String) -> Unit)? = null

        private fun prefs(context: Context) =
            context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

        fun getPhrase(context: Context): String =
            prefs(context).getString(KEY_PHRASE, DEFAULT_PHRASE)
                ?.trim()
                ?.takeIf { it.isNotEmpty() }
                ?: DEFAULT_PHRASE

        fun isEnabled(context: Context): Boolean =
            prefs(context).getBoolean(KEY_ENABLED, false)

        fun getLocale(context: Context): String =
            prefs(context).getString(KEY_LOCALE, DEFAULT_LOCALE) ?: DEFAULT_LOCALE

        fun getConfig(context: Context): Map<String, Any?> {
            val micGranted = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.RECORD_AUDIO,
            ) == PackageManager.PERMISSION_GRANTED
            return mapOf(
                "enabled" to isEnabled(context),
                "phrase" to getPhrase(context),
                "locale" to getLocale(context),
                "running" to isRunning,
                "hasMicPermission" to micGranted,
            )
        }

        fun savePhrase(context: Context, phrase: String) {
            val clean = phrase.trim().takeIf { it.isNotEmpty() } ?: DEFAULT_PHRASE
            prefs(context).edit().putString(KEY_PHRASE, clean).apply()
            if (isRunning) {
                val intent = Intent(context, WakeWordService::class.java).apply {
                    action = ACTION_UPDATE_PHRASE
                }
                ContextCompat.startForegroundService(context, intent)
            }
        }

        fun saveEnabled(context: Context, enabled: Boolean) {
            prefs(context).edit().putBoolean(KEY_ENABLED, enabled).apply()
        }

        fun start(context: Context) {
            val intent = Intent(context, WakeWordService::class.java).apply {
                action = ACTION_START
            }
            ContextCompat.startForegroundService(context, intent)
        }

        fun stop(context: Context) {
            saveEnabled(context, false)
            context.stopService(Intent(context, WakeWordService::class.java))
        }

        fun pause(context: Context) {
            isPaused = true
            if (isRunning) {
                val intent = Intent(context, WakeWordService::class.java).apply {
                    action = ACTION_PAUSE
                }
                context.startService(intent)
            }
        }

        fun resume(context: Context) {
            isPaused = false
            if (isRunning) {
                val intent = Intent(context, WakeWordService::class.java).apply {
                    action = ACTION_RESUME
                }
                context.startService(intent)
            }
        }

        /**
         * Fuzzy sliding-window wake phrase matcher (accent-insensitive, case-insensitive,
         * with Levenshtein typo tolerance), returning `(matched, trailingCommand)`.
         */
        fun matchWakePhrase(transcript: String, phrase: String): Pair<Boolean, String> {
            val phraseTokens = normalizeText(phrase).split(' ').filter { it.isNotEmpty() }
            if (phraseTokens.isEmpty()) return Pair(false, "")

            val spans = Regex("[^\\s,.;:!?()\\[\\]\"'«»-]+").findAll(transcript).toList()
            val normWords = mutableListOf<Pair<String, Int>>()
            for (m in spans) {
                val n = normalizeText(m.value)
                if (n.isEmpty()) continue
                for (sub in n.split(' ').filter { it.isNotEmpty() }) {
                    normWords.add(Pair(sub, m.range.last + 1))
                }
            }
            val k = phraseTokens.size
            if (normWords.size < k) return Pair(false, "")

            for (i in 0..(normWords.size - k)) {
                var ok = true
                for (j in 0 until k) {
                    if (!tokensFuzzyMatch(normWords[i + j].first, phraseTokens[j])) {
                        ok = false
                        break
                    }
                }
                if (ok) {
                    val endOffset = normWords[i + k - 1].second
                    val trailing = if (endOffset < transcript.length) {
                        transcript.substring(endOffset)
                            .replace(Regex("^[\\s,.;:!?-]+"), "")
                            .trim()
                    } else {
                        ""
                    }
                    return Pair(true, trailing)
                }
            }
            return Pair(false, "")
        }

        private fun normalizeText(raw: String): String {
            val decomposed = Normalizer.normalize(raw.lowercase(), Normalizer.Form.NFD)
            return decomposed
                .replace(Regex("\\p{InCombiningDiacriticalMarks}+"), "")
                .replace("œ", "oe")
                .replace("æ", "ae")
                .replace(Regex("[^a-z0-9]+"), " ")
                .trim()
        }

        private fun tokensFuzzyMatch(word: String, target: String): Boolean {
            if (word == target) return true
            val dist = levenshtein(word, target)
            return when {
                target.length >= 7 -> dist <= 2
                target.length >= 4 -> dist <= 1
                else -> false
            }
        }

        private fun levenshtein(a: String, b: String): Int {
            if (a == b) return 0
            if (a.isEmpty()) return b.length
            if (b.isEmpty()) return a.length
            var prev = IntArray(b.length + 1) { it }
            var curr = IntArray(b.length + 1)
            for (i in 1..a.length) {
                curr[0] = i
                for (j in 1..b.length) {
                    val cost = if (a[i - 1] == b[j - 1]) 0 else 1
                    curr[j] = minOf(
                        curr[j - 1] + 1,
                        prev[j] + 1,
                        prev[j - 1] + cost,
                    )
                }
                val tmp = prev
                prev = curr
                curr = tmp
            }
            return prev[b.length]
        }
    }

    private val serviceScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val whisper by lazy { WhisperEngine(applicationContext, serviceScope) }
    private var listenLoopJob: Job? = null
    @Volatile
    private var cancelCapture = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                saveEnabled(applicationContext, false)
                cancelCapture = true
                listenLoopJob?.cancel()
                listenLoopJob = null
                isRunning = false
                isPaused = false
                ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
                stopSelf()
                return START_NOT_STICKY
            }

            ACTION_PAUSE -> {
                isPaused = true
                cancelCapture = true
                updateForegroundNotification()
                return START_NOT_STICKY
            }

            ACTION_RESUME -> {
                isPaused = false
                cancelCapture = false
                updateForegroundNotification()
                return START_NOT_STICKY
            }

            ACTION_UPDATE_PHRASE -> {
                updateForegroundNotification()
                return START_NOT_STICKY
            }

            else -> {
                val hasMic = ContextCompat.checkSelfPermission(
                    this,
                    Manifest.permission.RECORD_AUDIO,
                ) == PackageManager.PERMISSION_GRANTED
                if (!hasMic) {
                    Log.w(TAG, "RECORD_AUDIO permission missing; stopping WakeWordService")
                    saveEnabled(applicationContext, false)
                    isRunning = false
                    stopSelf()
                    return START_NOT_STICKY
                }

                isPaused = false
                cancelCapture = false
                ensureChannels()
                val notif = buildForegroundNotification()
                val fgType = if (Build.VERSION.SDK_INT >= 30) {
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                } else {
                    0
                }
                ServiceCompat.startForeground(this, NOTIF_ID, notif, fgType)
                isRunning = true
                ensureLoopRunning()
                return START_NOT_STICKY
            }
        }
    }

    private fun ensureLoopRunning() {
        if (listenLoopJob?.isActive == true) return
        listenLoopJob = serviceScope.launch {
            while (isActive && isRunning) {
                if (isPaused) {
                    delay(300L)
                    continue
                }
                try {
                    val phrase = getPhrase(applicationContext)
                    val transcript = captureAndTranscribeOnce()
                    if (transcript.isNotBlank()) {
                        val (matched, trailing) = matchWakePhrase(transcript, phrase)
                        if (matched) {
                            Log.i(TAG, "Wake phrase matched: \"$transcript\" trailing=\"$trailing\"")
                            onWakeTriggered(transcript, trailing, phrase)
                            delay(2500L)
                        }
                    } else {
                        delay(150L)
                    }
                } catch (e: SecurityException) {
                    Log.w(TAG, "Microphone access revoked", e)
                    saveEnabled(applicationContext, false)
                    withContext(Dispatchers.Main) {
                        stopSelf()
                    }
                    break
                } catch (e: Exception) {
                    Log.w(TAG, "Wake loop iteration error: ${e.message}")
                    delay(800L)
                }
            }
        }
    }

    private suspend fun captureAndTranscribeOnce(): String {
        if (whisper.isInstalled()) {
            val res = whisper.listen { recordWakeUtterance() }
            return (res["text"] as? String).orEmpty().trim()
        }
        val pcm = recordWakeUtterance() ?: return ""
        if (Build.VERSION.SDK_INT < 33) {
            // Audio file STT requires API 33+ or offline Whisper model.
            delay(1500L)
            return ""
        }
        val tmp = File(cacheDir, "wake_${System.currentTimeMillis()}.pcm")
        return try {
            tmp.writeBytes(pcm)
            val locale = getLocale(applicationContext)
            val onDev = withTimeoutOrNull(7000L) {
                transcribePcmFile(tmp, locale, onDevice = true)
            }
            if (!onDev.isNullOrBlank()) return onDev
            withTimeoutOrNull(7000L) {
                transcribePcmFile(tmp, locale, onDevice = false)
            }.orEmpty()
        } finally {
            try { tmp.delete() } catch (_: Exception) {}
        }
    }

    @SuppressLint("MissingPermission")
    private suspend fun recordWakeUtterance(): ByteArray? {
        if (isPaused || cancelCapture) return null
        val minBuf = AudioRecord.getMinBufferSize(
            RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        if (minBuf <= 0) return null

        val rec = AudioRecord(
            MediaRecorder.AudioSource.VOICE_RECOGNITION,
            RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
            maxOf(minBuf, FRAME * 8),
        )
        if (rec.state != AudioRecord.STATE_INITIALIZED) {
            rec.release()
            return null
        }

        val frame = ShortArray(FRAME)
        val preRoll = ArrayDeque<ShortArray>(16)
        val out = ByteArrayOutputStream()
        var speaking = false
        var loudRun = 0
        var silentRun = 0
        var frames = 0
        val maxFrames = 250 // ~5.0s max utterance
        val endSilenceFrames = 28 // ~560ms silence
        val pollResetFrames = 300 // ~6.0s periodic refresh

        try {
            rec.startRecording()
            var noiseFloor = 180.0
            while (serviceScope.isActive && !isPaused && !cancelCapture) {
                val n = rec.read(frame, 0, FRAME)
                if (n <= 0) break
                frames++

                var sumSq = 0.0
                for (i in 0 until n) {
                    val v = frame[i].toDouble()
                    sumSq += v * v
                }
                val rms = sqrt(sumSq / n)
                if (!speaking && frames <= 10) {
                    noiseFloor = (noiseFloor * 0.7) + (rms * 0.3)
                }
                val threshold = maxOf(220.0, noiseFloor * 2.4)
                val copy = frame.copyOf(n)

                if (!speaking) {
                    preRoll.addLast(copy)
                    if (preRoll.size > 15) preRoll.removeFirst()
                    loudRun = if (rms > threshold) loudRun + 1 else 0
                    if (loudRun >= 3) {
                        speaking = true
                        preRoll.forEach { writeShorts(out, it) }
                        preRoll.clear()
                    } else if (frames >= pollResetFrames) {
                        return null
                    }
                } else {
                    writeShorts(out, copy)
                    silentRun = if (rms > threshold * 0.8) 0 else silentRun + 1
                    if (silentRun >= endSilenceFrames || frames >= maxFrames) {
                        break
                    }
                }
            }
        } finally {
            try { rec.stop() } catch (_: Exception) {}
            rec.release()
        }
        return if (speaking && !isPaused && !cancelCapture) out.toByteArray() else null
    }

    private fun writeShorts(out: ByteArrayOutputStream, samples: ShortArray) {
        for (v in samples) {
            out.write(v.toInt() and 0xFF)
            out.write((v.toInt() shr 8) and 0xFF)
        }
    }

    private suspend fun transcribePcmFile(
        file: File,
        locale: String,
        onDevice: Boolean,
    ): String = withContext(Dispatchers.Main) {
        if (Build.VERSION.SDK_INT < 33) return@withContext ""
        val canOnDevice = onDevice && SpeechRecognizer.isOnDeviceRecognitionAvailable(applicationContext)
        if (onDevice && !canOnDevice) return@withContext ""

        suspendCancellableCoroutine { cont ->
            val recognizer = if (canOnDevice) {
                SpeechRecognizer.createOnDeviceSpeechRecognizer(applicationContext)
            } else {
                SpeechRecognizer.createSpeechRecognizer(applicationContext)
            }
            val pfd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
            fun finish(text: String) {
                try { recognizer.destroy() } catch (_: Exception) {}
                try { pfd.close() } catch (_: Exception) {}
                if (cont.isActive) cont.resume(text)
            }
            recognizer.setRecognitionListener(object : RecognitionListener {
                override fun onReadyForSpeech(params: Bundle?) = Unit
                override fun onBeginningOfSpeech() = Unit
                override fun onRmsChanged(rmsdB: Float) = Unit
                override fun onBufferReceived(buffer: ByteArray?) = Unit
                override fun onEndOfSpeech() = Unit
                override fun onPartialResults(partialResults: Bundle?) = Unit
                override fun onEvent(eventType: Int, params: Bundle?) = Unit
                override fun onError(error: Int) = finish("")
                override fun onResults(results: Bundle?) {
                    val txt = results
                        ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        ?.firstOrNull()
                        ?.trim()
                        .orEmpty()
                    finish(txt)
                }
            })
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, pfd)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, 1)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE, RATE)
            }
            cont.invokeOnCancellation {
                mainHandler.post { finish("") }
            }
            recognizer.startListening(intent)
        }
    }

    private fun onWakeTriggered(transcript: String, trailingCommand: String, phrase: String) {
        mainHandler.post {
            onWakeDetected?.invoke(transcript, trailingCommand)
        }
        val launchIntent = Intent(applicationContext, MainActivity::class.java).apply {
            action = MainActivity.ACTION_NOKLYR_WAKE
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(MainActivity.EXTRA_TRAILING_COMMAND, trailingCommand)
            putExtra(MainActivity.EXTRA_AUTO_LISTEN, trailingCommand.isBlank())
        }
        try {
            startActivity(launchIntent)
        } catch (e: Exception) {
            Log.w(TAG, "Direct activity launch deferred to notification: ${e.message}")
        }

        // Fallback heads-up notification in case Android 14+ BAL suppresses activity start.
        val pending = PendingIntent.getActivity(
            this,
            106,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val preview = if (trailingCommand.isNotBlank()) {
            trailingCommand.take(min(120, trailingCommand.length))
        } else {
            "Appuyez pour dicter votre demande à Noklyr"
        }
        val notif = NotificationCompat.Builder(this, TRIGGER_CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("« $phrase » détecté")
            .setContentText(preview)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setTimeoutAfter(8000L)
            .setContentIntent(pending)
            .build()
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            nm?.notify(TRIGGER_NOTIF_ID, notif)
        } catch (_: SecurityException) {}
    }

    private fun ensureChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (nm.getNotificationChannel(CHANNEL_ID) == null) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, CHANNEL_NAME, NotificationManager.IMPORTANCE_LOW).apply {
                    description = "Service micro opt-in détectant le mot-clé d'éveil Noklyr."
                    setShowBadge(false)
                },
            )
        }
        if (nm.getNotificationChannel(TRIGGER_CHANNEL_ID) == null) {
            nm.createNotificationChannel(
                NotificationChannel(
                    TRIGGER_CHANNEL_ID,
                    TRIGGER_CHANNEL_NAME,
                    NotificationManager.IMPORTANCE_HIGH,
                ).apply {
                    description = "Notification rapide lorsqu'un mot-clé Noklyr est reconnu."
                },
            )
        }
    }

    private fun updateForegroundNotification() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        try {
            nm.notify(NOTIF_ID, buildForegroundNotification())
        } catch (_: SecurityException) {}
    }

    private fun buildForegroundNotification(): Notification {
        val phrase = getPhrase(applicationContext)
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPending = PendingIntent.getActivity(
            this,
            105,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val stopIntent = Intent(this, WakeWordService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPending = PendingIntent.getService(
            this,
            107,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val title = if (isPaused) {
            "Écoute « $phrase » en pause"
        } else {
            "Écoute « $phrase » active"
        }
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText("Service micro actif · appuyez pour ouvrir Noklyr")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(openPending)
            .addAction(0, "Arrêter", stopPending)
            .build()
    }

    override fun onDestroy() {
        isRunning = false
        isPaused = false
        cancelCapture = true
        listenLoopJob?.cancel()
        serviceScope.launch {
            try { whisper.release() } catch (_: Exception) {}
        }
        serviceScope.cancel()
        super.onDestroy()
    }
}
