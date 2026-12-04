package com.noklyr.noklyr

import android.content.Context
import com.google.mediapipe.tasks.genai.llminference.LlmInference
import java.io.File

/**
 * Google AI Edge / MediaPipe LLM Inference bridge (same engine as Google AI Edge Gallery).
 * Runs local `.task` / `.bin` / `.litertlm` models (Gemma 3, Qwen 2.5, etc.)
 * 100% on-device on Android GPU/CPU with real token-by-token streaming.
 */
class LocalLlmBridge(private val context: Context) {
    private var cachedPath: String? = null
    private var llmInference: LlmInference? = null
    private val lock = Any()

    fun generate(modelPath: String, prompt: String): String {
        val engine = getOrCreateEngine(validatePath(modelPath))
        return engine.generateResponse(prompt)
    }

    fun generateStream(
        modelPath: String,
        prompt: String,
        onPartial: (String, Boolean) -> Unit,
    ) {
        val engine = getOrCreateEngine(validatePath(modelPath))
        engine.generateResponseAsync(prompt) { partialResult, done ->
            onPartial(partialResult ?: "", done)
        }
    }

    fun unload() {
        synchronized(lock) {
            try {
                llmInference?.close()
            } catch (_: Exception) {
            }
            llmInference = null
            cachedPath = null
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

    private fun getOrCreateEngine(path: String): LlmInference {
        synchronized(lock) {
            val existing = llmInference
            if (existing != null && cachedPath == path) {
                return existing
            }
            try {
                existing?.close()
            } catch (_: Exception) {
            }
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
            cachedPath = path
            return created
        }
    }
}
