package com.noklyr.noklyr

import android.app.ActivityManager
import android.content.Context
import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.SamplerConfig
import com.google.mediapipe.tasks.genai.llminference.LlmInference
import java.io.File

/**
 * Dual On-Device LLM Inference bridge (same engines as Google AI Edge Gallery):
 * - `.litertlm` files (Gemma 4 E2B / Gemma 4 E4B) -> Google LiteRT-LM (`com.google.ai.edge.litertlm`)
 * - `.task` files (Qwen 2.5 / Gemma 3) -> MediaPipe GenAI (`com.google.mediapipe:tasks-genai`)
 */
class LocalLlmBridge(private val context: Context) {
    private var cachedTaskPath: String? = null
    private var llmInference: LlmInference? = null

    private var cachedLiteRtPath: String? = null
    private var liteRtEngine: Engine? = null

    private val lock = Any()

    suspend fun generate(modelPath: String, prompt: String): String {
        val path = validatePath(modelPath)
        if (path.endsWith(".litertlm", ignoreCase = true)) {
            val sb = StringBuilder()
            generateLiteRtStream(path, prompt) { chunk, _ -> sb.append(chunk) }
            return sb.toString()
        }
        val engine = getOrCreateTaskEngine(path)
        return engine.generateResponse(prompt)
    }

    suspend fun generateStream(
        modelPath: String,
        prompt: String,
        onPartial: (String, Boolean) -> Unit,
    ) {
        val path = validatePath(modelPath)
        if (path.endsWith(".litertlm", ignoreCase = true)) {
            generateLiteRtStream(path, prompt, onPartial)
            return
        }
        val engine = getOrCreateTaskEngine(path)
        engine.generateResponseAsync(prompt) { partialResult, done ->
            onPartial(partialResult ?: "", done)
        }
    }

    private suspend fun generateLiteRtStream(
        path: String,
        prompt: String,
        onPartial: (String, Boolean) -> Unit,
    ) {
        val engine = getOrCreateLiteRtEngine(path)
        val config = ConversationConfig(
            samplerConfig = SamplerConfig(
                topK = 40,
                topP = 0.95,
                temperature = 0.7,
            ),
        )
        engine.createConversation(config).use { conversation ->
            conversation.sendMessageAsync(prompt).collect { chunk ->
                val text = chunk.toString()
                if (text.isNotEmpty()) {
                    onPartial(text, false)
                }
            }
            onPartial("", true)
        }
    }

    fun unload() {
        synchronized(lock) {
            try {
                llmInference?.close()
            } catch (_: Exception) {
            }
            llmInference = null
            cachedTaskPath = null

            try {
                liteRtEngine?.close()
            } catch (_: Exception) {
            }
            liteRtEngine = null
            cachedLiteRtPath = null
        }
    }

    private fun validatePath(modelPath: String): String {
        val file = File(modelPath)
        if (!file.exists() || !file.canRead()) {
            throw IllegalArgumentException(
                "Local model file not found or unreadable: $modelPath",
            )
        }
        return file.absolutePath
    }

    private fun getMemoryInfo(): ActivityManager.MemoryInfo {
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        return ActivityManager.MemoryInfo().also { am.getMemoryInfo(it) }
    }

    private fun checkRamSafety(file: File, mem: ActivityManager.MemoryInfo) {
        val sizeGb = file.length() / (1024.0 * 1024.0 * 1024.0)
        val totalGb = mem.totalMem / (1024.0 * 1024.0 * 1024.0)
        val availGb = mem.availMem / (1024.0 * 1024.0 * 1024.0)
        // Models > 3.0 GB (e.g. Gemma 4 E4B = 3.65 GB) trigger Android LMKD OOM on 8 GB RAM devices.
        if (sizeGb >= 3.0 && totalGb < 9.5) {
            throw IllegalStateException(
                String.format(
                    "Insufficient device RAM for %s (%.2f GB) on this %.1f GB RAM phone (%.1f GB free). " +
                        "Use Gemma 4 E2B IT (~2.6 GB) or Qwen 2.5 1.5B Q8 (~1.4 GB) on 8 GB devices (E4B requires 12 GB+ RAM).",
                    file.name,
                    sizeGb,
                    totalGb,
                    availGb,
                ),
            )
        }
    }

    private fun getOrCreateLiteRtEngine(path: String): Engine {
        synchronized(lock) {
            val existing = liteRtEngine
            if (existing != null && cachedLiteRtPath == path) {
                return existing
            }
            unload()
            val file = File(path)
            val mem = getMemoryInfo()
            checkRamSafety(file, mem)

            val totalGb = mem.totalMem / (1024.0 * 1024.0 * 1024.0)
            val availGb = mem.availMem / (1024.0 * 1024.0 * 1024.0)
            // On 8 GB RAM phones, GPU MLDrift weight compilation spikes RAM and triggers Android LMKD.
            // CPU backend uses memory-mapped weights with significantly lower peak RAM.
            val useGpuFirst = totalGb >= 10.0 && availGb >= 3.5
            val maxTokens = if (totalGb < 10.0) 1024 else 2048
            val cachePath = context.cacheDir.absolutePath

            val created = if (useGpuFirst) {
                try {
                    Engine(
                        EngineConfig(
                            modelPath = path,
                            backend = Backend.GPU(),
                            maxNumTokens = maxTokens,
                            cacheDir = cachePath,
                        ),
                    ).apply { initialize() }
                } catch (_: Exception) {
                    Engine(
                        EngineConfig(
                            modelPath = path,
                            backend = Backend.CPU(),
                            maxNumTokens = maxTokens,
                            cacheDir = cachePath,
                        ),
                    ).apply { initialize() }
                }
            } else {
                Engine(
                    EngineConfig(
                        modelPath = path,
                        backend = Backend.CPU(),
                        maxNumTokens = maxTokens,
                        cacheDir = cachePath,
                    ),
                ).apply { initialize() }
            }
            liteRtEngine = created
            cachedLiteRtPath = path
            return created
        }
    }

    private fun getOrCreateTaskEngine(path: String): LlmInference {
        synchronized(lock) {
            val existing = llmInference
            if (existing != null && cachedTaskPath == path) {
                return existing
            }
            unload()
            val preferGpu = path.contains("gpu", ignoreCase = true) ||
                path.contains("int4", ignoreCase = true)
            val created = if (preferGpu) {
                try {
                    LlmInference.createFromOptions(
                        context,
                        LlmInference.LlmInferenceOptions.builder()
                            .setModelPath(path)
                            .setMaxTokens(1024)
                            .setPreferredBackend(LlmInference.Backend.GPU)
                            .build(),
                    )
                } catch (_: Exception) {
                    LlmInference.createFromOptions(
                        context,
                        LlmInference.LlmInferenceOptions.builder()
                            .setModelPath(path)
                            .setMaxTokens(1024)
                            .build(),
                    )
                }
            } else {
                LlmInference.createFromOptions(
                    context,
                    LlmInference.LlmInferenceOptions.builder()
                        .setModelPath(path)
                        .setMaxTokens(1024)
                        .build(),
                )
            }
            llmInference = created
            cachedTaskPath = path
            return created
        }
    }
}
