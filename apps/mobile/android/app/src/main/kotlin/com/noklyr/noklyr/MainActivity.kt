package com.noklyr.noklyr

import com.google.mlkit.genai.common.DownloadStatus
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.prompt.Generation
import com.google.mlkit.genai.prompt.TextPart
import com.google.mlkit.genai.prompt.generateContentRequest
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainActivity : FlutterActivity() {
    private val aiCoreChannelName = "com.noklyr.app/aicore"
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, aiCoreChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isAvailable" -> {
                        scope.launch {
                            val available = try {
                                val client = Generation.getClient()
                                try {
                                    val status = client.checkStatus()
                                    status == FeatureStatus.AVAILABLE ||
                                        status == FeatureStatus.DOWNLOADABLE ||
                                        status == FeatureStatus.DOWNLOADING
                                } finally {
                                    client.close()
                                }
                            } catch (_: Exception) {
                                false
                            }
                            withContext(Dispatchers.Main) {
                                result.success(available)
                            }
                        }
                    }

                    "generate" -> {
                        val prompt = call.argument<String>("prompt")
                        if (prompt.isNullOrBlank()) {
                            result.error("INVALID_ARG", "Prompt is required", null)
                            return@setMethodCallHandler
                        }
                        scope.launch {
                            try {
                                val text = runOnDeviceInference(prompt)
                                withContext(Dispatchers.Main) {
                                    if (text != null) {
                                        result.success(text)
                                    } else {
                                        result.error(
                                            "AICORE_UNAVAILABLE",
                                            "Gemini Nano is not available on this device",
                                            null,
                                        )
                                    }
                                }
                            } catch (e: Exception) {
                                withContext(Dispatchers.Main) {
                                    result.error(
                                        "AICORE_ERROR",
                                        e.message ?: "AICore inference failed",
                                        null,
                                    )
                                }
                            }
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private suspend fun runOnDeviceInference(promptText: String): String? {
        val client = Generation.getClient()
        try {
            when (client.checkStatus()) {
                FeatureStatus.AVAILABLE -> Unit
                FeatureStatus.DOWNLOADABLE, FeatureStatus.DOWNLOADING -> {
                    var completed = false
                    client.download().collect { status ->
                        if (status is DownloadStatus.DownloadCompleted) {
                            completed = true
                        }
                    }
                    if (!completed) return null
                }
                else -> return null
            }

            val request = generateContentRequest(TextPart(promptText)) {
                temperature = 0.2f
                topK = 16
                candidateCount = 1
            }
            val response = client.generateContent(request)
            return response.candidates.firstOrNull()?.text
        } finally {
            client.close()
        }
    }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }
}
