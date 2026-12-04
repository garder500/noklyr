package com.noklyr.noklyr

import android.content.Context
import android.util.Log
import com.k2fsa.sherpa.onnx.OfflineModelConfig
import com.k2fsa.sherpa.onnx.OfflineRecognizer
import com.k2fsa.sherpa.onnx.OfflineRecognizerConfig
import com.k2fsa.sherpa.onnx.OfflineWhisperModelConfig
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.File
import java.net.HttpURLConnection
import java.net.URI

/**
 * Offline Whisper (sherpa-onnx, base int8 ~160 MB) for Translate Pro's auto
 * voice mode: transcribes AND detects the spoken language of one utterance,
 * which the phone's Google speech service cannot do.
 *
 * The model is downloaded on demand into filesDir/whisper/base and kept loaded
 * between utterances (released when Translate Pro closes).
 */
class WhisperEngine(private val context: Context, private val scope: CoroutineScope) {

    companion object {
        private const val TAG = "NoklyrWhisper"
        private const val RATE = 16000
        private const val BASE_URL =
            "https://huggingface.co/csukuangfj/sherpa-onnx-whisper-base/resolve/main/"
        private val FILES = listOf(
            "base-encoder.int8.onnx" to 29_120_534L,
            "base-decoder.int8.onnx" to 130_672_026L,
            "base-tokens.txt" to 816_730L,
        )
        private val TOTAL = FILES.sumOf { it.second }
    }

    private val dir get() = File(context.filesDir, "whisper/base")
    private val mutex = Mutex()
    private var recognizer: OfflineRecognizer? = null
    private var recognizerLanguage: String? = null
    private var lastSamples: FloatArray? = null

    @Volatile private var downloading = false
    @Volatile private var downloaded = 0L
    @Volatile private var downloadError: String? = null

    fun isInstalled(): Boolean =
        FILES.all { (name, size) -> File(dir, name).let { it.exists() && it.length() == size } }

    fun status(): Map<String, Any?> = mapOf(
        "installed" to isInstalled(),
        "downloading" to downloading,
        "progress" to if (TOTAL > 0) downloaded.toDouble() / TOTAL else 0.0,
        "sizeMb" to TOTAL / 1_000_000,
        "error" to downloadError,
    )

    fun startDownload() {
        if (downloading || isInstalled()) return
        downloading = true
        downloadError = null
        downloaded = 0
        scope.launch(Dispatchers.IO) {
            try {
                dir.mkdirs()
                for ((name, size) in FILES) {
                    val target = File(dir, name)
                    if (target.exists() && target.length() == size) {
                        downloaded += size
                        continue
                    }
                    val part = File(dir, "$name.part")
                    val conn = URI(BASE_URL + name).toURL().openConnection() as HttpURLConnection
                    conn.instanceFollowRedirects = true
                    conn.connectTimeout = 20_000
                    conn.readTimeout = 30_000
                    conn.inputStream.use { input ->
                        part.outputStream().use { out ->
                            val buf = ByteArray(64 * 1024)
                            while (true) {
                                val n = input.read(buf)
                                if (n < 0) break
                                out.write(buf, 0, n)
                                downloaded += n
                            }
                        }
                    }
                    check(part.length() == size) { "$name: got ${part.length()} bytes, expected $size" }
                    check(part.renameTo(target)) { "cannot rename $name" }
                }
                Log.i(TAG, "model downloaded to $dir")
            } catch (e: Exception) {
                Log.e(TAG, "download failed", e)
                downloadError = e.message ?: e.toString()
            } finally {
                downloading = false
            }
        }
    }

    suspend fun delete() = mutex.withLock {
        releaseLocked()
        dir.deleteRecursively()
    }

    /** Frees the loaded model (~200 MB), waiting for a running transcription. */
    suspend fun release() = mutex.withLock { releaseLocked() }

    private fun releaseLocked() {
        try { recognizer?.release() } catch (_: Exception) {}
        recognizer = null
        recognizerLanguage = null
        lastSamples = null
    }

    /** Must hold [mutex]. language "" = auto-detect. */
    private fun recognizerFor(language: String): OfflineRecognizer {
        val existing = recognizer
        val config = OfflineRecognizerConfig(
            modelConfig = OfflineModelConfig(
                whisper = OfflineWhisperModelConfig(
                    encoder = File(dir, FILES[0].first).absolutePath,
                    decoder = File(dir, FILES[1].first).absolutePath,
                    language = language,
                    task = "transcribe",
                ),
                tokens = File(dir, FILES[2].first).absolutePath,
                numThreads = 4,
                provider = "cpu",
                debug = false,
            ),
            decodingMethod = "greedy_search",
        )
        if (existing != null) {
            if (recognizerLanguage != language) {
                existing.setConfig(config)
                recognizerLanguage = language
            }
            return existing
        }
        val t0 = System.currentTimeMillis()
        val created = OfflineRecognizer(null, config)
        Log.i(TAG, "model loaded in ${System.currentTimeMillis() - t0} ms")
        recognizer = created
        recognizerLanguage = language
        return created
    }

    private fun transcribe(samples: FloatArray, language: String): Map<String, Any?> {
        val t0 = System.currentTimeMillis()
        val rec = recognizerFor(language)
        val stream = rec.createStream()
        try {
            stream.acceptWaveform(samples, RATE)
            rec.decode(stream)
            val r = rec.getResult(stream)
            val lang = r.lang.replace(Regex("[^a-zA-Z-]"), "").lowercase()
            val ms = System.currentTimeMillis() - t0
            Log.i(TAG, "transcribe lang=${language.ifEmpty { "auto" }} -> [$lang] \"${r.text}\" (${ms} ms)")
            return mapOf("text" to r.text.trim(), "lang" to lang, "ms" to ms)
        } finally {
            stream.release()
        }
    }

    /** Records one utterance with [record] and transcribes it (auto language). */
    suspend fun listen(record: suspend () -> ByteArray?): Map<String, Any?> {
        check(isInstalled()) { "Whisper model not downloaded" }
        val pcm = record() ?: return mapOf("text" to "", "lang" to "")
        val samples = FloatArray(pcm.size / 2) { i ->
            val v = (pcm[2 * i].toInt() and 0xFF) or (pcm[2 * i + 1].toInt() shl 8)
            v.toShort() / 32768f
        }
        return withContext(Dispatchers.Default) {
            mutex.withLock {
                lastSamples = samples
                transcribe(samples, "")
            }
        }
    }

    /** Re-transcribes the last utterance forcing [language] ("fr", "en"...). */
    suspend fun forceLast(language: String): Map<String, Any?> = withContext(Dispatchers.Default) {
        mutex.withLock {
            val samples = lastSamples ?: return@withLock mapOf("text" to "", "lang" to language)
            transcribe(samples, language)
        }
    }
}
