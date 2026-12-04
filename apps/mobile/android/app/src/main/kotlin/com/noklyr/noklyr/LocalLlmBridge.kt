package com.noklyr.noklyr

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

    private fun getOrCreateLiteRtEngine(path: String): Engine {
        synchronized(lock) {
            val existing = liteRtEngine
            if (existing != null && cachedLiteRtPath == path) {
                return existing
            }
            unload()
            val created = try {
                Engine(
                    EngineConfig(
                        modelPath = path,
                        backend = Backend.GPU(),
                        maxNumTokens = 2048,
                    ),
                ).apply { initialize() }
            } catch (_: Exception) {
                Engine(
                    EngineConfig(
                        modelPath = path,
                        backend = Backend.CPU(),
                        maxNumTokens = 2048,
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
