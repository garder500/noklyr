package com.noklyr.noklyr

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.Bundle
import android.os.ParcelFileDescriptor
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.util.Log
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.isActive
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.io.File
import java.io.FileOutputStream
import kotlin.coroutines.resume
import kotlin.math.sqrt

/**
 * "Listen in both languages": records ONE utterance (energy VAD), then has the
 * speech service transcribe the same audio once per locale (Android 13+
 * EXTRA_AUDIO_SOURCE). The caller picks the transcript that best matches its
 * own language. Needed because the bound recognizer on some phones ignores
 * EXTRA_ENABLE_LANGUAGE_DETECTION / LANGUAGE_SWITCH.
 */
class DualSpeechRecognizer(private val context: Context) {

    companion object {
        private const val TAG = "NoklyrSTT"
        private const val RATE = 16000
        private const val FRAME = 320 // 20 ms @ 16 kHz
    }

    @Volatile private var stopRequested = false

    fun stop() {
        stopRequested = true
    }

    /** Returns {supported, a:{text,confidence,error}, b:{...}, speechMs}. */
    suspend fun listenDual(localeA: String, localeB: String): Map<String, Any?> {
        if (Build.VERSION.SDK_INT < 33) {
            return mapOf("supported" to false, "reason" to "sdk<33")
        }
        stopRequested = false
        val pcm = withContext(Dispatchers.IO) { recordUtterance() }
            ?: return mapOf("supported" to true, "a" to null, "b" to null, "speechMs" to 0)
        val file = File(context.cacheDir, "noklyr_dual_${System.currentTimeMillis()}.pcm")
        try {
            withContext(Dispatchers.IO) { FileOutputStream(file).use { it.write(pcm) } }
            val speechMs = pcm.size / 2 * 1000 / RATE
            val a = transcribe(file, localeA)
            val b = transcribe(file, localeB)
            Log.i(TAG, "dual $localeA=$a | $localeB=$b (${speechMs}ms)")
            // Speech WAS detected by the VAD: two empty transcripts mean the
            // service did not read the audio file (it re-listens to the mic instead).
            val unsupported = listOf(a, b).all { (it["text"] as? String).isNullOrEmpty() }
            return mapOf(
                "supported" to !unsupported,
                "a" to a,
                "b" to b,
                "speechMs" to speechMs,
            )
        } finally {
            file.delete()
        }
    }

    /** Energy-based VAD recording. Null when nothing was said. */
    @SuppressLint("MissingPermission")
    suspend fun recordUtterance(): ByteArray? {
        stopRequested = false
        val minBuf = AudioRecord.getMinBufferSize(
            RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
        )
        val rec = AudioRecord(
            MediaRecorder.AudioSource.VOICE_RECOGNITION,
            RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
            maxOf(minBuf, FRAME * 2 * 8),
        )
        if (rec.state != AudioRecord.STATE_INITIALIZED) {
            rec.release()
            throw IllegalStateException("Microphone unavailable")
        }
        val out = java.io.ByteArrayOutputStream()
        val preRoll = ArrayDeque<ShortArray>() // keep ~300 ms before speech starts
        val frame = ShortArray(FRAME)
        var noise = 0.0
        var calibrated = 0
        var speaking = false
        var loudRun = 0
        var silentRun = 0
        var frames = 0
        val startTimeoutFrames = 7000 / 20
        val maxFrames = 15000 / 20
        val endSilenceFrames = 900 / 20
        try {
            rec.startRecording()
            while (kotlin.coroutines.coroutineContext.isActive && !stopRequested) {
                val n = rec.read(frame, 0, FRAME)
                if (n <= 0) continue
                frames++
                var sum = 0.0
                for (i in 0 until n) sum += frame[i].toDouble() * frame[i]
                val rms = sqrt(sum / n)
                if (calibrated < 15) { // first 300 ms: noise floor
                    noise = (noise * calibrated + rms) / (calibrated + 1)
                    calibrated++
                }
                val threshold = maxOf(noise * 2.5, 350.0)
                val copy = frame.copyOf(n)
                if (!speaking) {
                    preRoll.addLast(copy)
                    if (preRoll.size > 15) preRoll.removeFirst()
                    loudRun = if (rms > threshold) loudRun + 1 else 0
                    if (loudRun >= 3) {
                        speaking = true
                        preRoll.forEach { writeShorts(out, it) }
                        preRoll.clear()
                    } else if (frames > startTimeoutFrames) {
                        return null
                    }
                } else {
                    writeShorts(out, copy)
                    silentRun = if (rms > threshold * 0.8) 0 else silentRun + 1
                    if (silentRun >= endSilenceFrames || frames > maxFrames) break
                }
            }
        } finally {
            try { rec.stop() } catch (_: Exception) {}
            rec.release()
        }
        return if (speaking && !stopRequested) out.toByteArray() else null
    }

    private fun writeShorts(out: java.io.ByteArrayOutputStream, s: ShortArray) {
        for (v in s) {
            out.write(v.toInt() and 0xFF)
            out.write((v.toInt() shr 8) and 0xFF)
        }
    }

    /** Transcribes the PCM [file] in [locale]: {text, confidence, error}. */
    private suspend fun transcribe(file: File, locale: String): Map<String, Any?> =
        withContext(Dispatchers.Main) {
            // On-device first (fast, offline, file input well supported), then the
            // default service when on-device gave nothing (language not installed…).
            val onDevice = withTimeoutOrNull(12000L) { transcribeWith(file, locale, onDevice = true) }
            if (onDevice != null && (onDevice["text"] as? String).orEmpty().isNotEmpty()) {
                return@withContext onDevice
            }
            withTimeoutOrNull(12000L) { transcribeWith(file, locale, onDevice = false) }
                ?: onDevice
                ?: mapOf("text" to "", "confidence" to -1.0, "error" to -2)
        }

    private suspend fun transcribeWith(
        file: File,
        locale: String,
        onDevice: Boolean,
    ): Map<String, Any?> = suspendCancellableCoroutine { cont ->
        val canOnDevice = onDevice && SpeechRecognizer.isOnDeviceRecognitionAvailable(context)
        if (onDevice && !canOnDevice) {
            cont.resume(mapOf("text" to "", "confidence" to -1.0, "error" to 13))
            return@suspendCancellableCoroutine
        }
        val recognizer = if (canOnDevice) {
            SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
        } else {
            SpeechRecognizer.createSpeechRecognizer(context)
        }
        val pfd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        fun finish(result: Map<String, Any?>) {
            try { recognizer.destroy() } catch (_: Exception) {}
            try { pfd.close() } catch (_: Exception) {}
            if (cont.isActive) cont.resume(result)
        }
        recognizer.setRecognitionListener(object : RecognitionListener {
            override fun onReadyForSpeech(params: Bundle?) = Unit
            override fun onBeginningOfSpeech() = Unit
            override fun onRmsChanged(rmsdB: Float) = Unit
            override fun onBufferReceived(buffer: ByteArray?) = Unit
            override fun onEndOfSpeech() = Unit
            override fun onPartialResults(partialResults: Bundle?) = Unit
            override fun onEvent(eventType: Int, params: Bundle?) = Unit
            override fun onError(error: Int) {
                Log.w(TAG, "dual transcribe $locale onDevice=$canOnDevice error=$error")
                finish(mapOf("text" to "", "confidence" to -1.0, "error" to error))
            }

            override fun onResults(results: Bundle?) {
                val text = results
                    ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                    ?.firstOrNull()?.trim() ?: ""
                val conf = results
                    ?.getFloatArray(SpeechRecognizer.CONFIDENCE_SCORES)
                    ?.firstOrNull()?.toDouble() ?: -1.0
                finish(mapOf("text" to text, "confidence" to conf, "onDevice" to canOnDevice))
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
            android.os.Handler(android.os.Looper.getMainLooper()).post {
                finish(mapOf("text" to "", "error" to -3))
            }
        }
        recognizer.startListening(intent)
    }
}
