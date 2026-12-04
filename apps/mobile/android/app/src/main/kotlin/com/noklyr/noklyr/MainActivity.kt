package com.noklyr.noklyr

import com.google.android.gms.tasks.Task
import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.genai.common.DownloadStatus
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.prompt.Generation
import com.google.mlkit.genai.prompt.TextPart
import com.google.mlkit.genai.prompt.generateContentRequest
import com.google.mlkit.nl.languageid.LanguageIdentification
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.TranslatorOptions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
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
                                            "Gemini Nano Feature 636 is not provisioned on this device",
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

                    "translate" -> {
                        val text = call.argument<String>("text")
                        val source = call.argument<String>("sourceLanguage") ?: "Auto"
                        val target = call.argument<String>("targetLanguage") ?: "English"
                        if (text.isNullOrBlank()) {
                            result.error("INVALID_ARG", "Text is required", null)
                            return@setMethodCallHandler
                        }
                        scope.launch {
                            try {
                                val translated = runMlKitTranslation(text, source, target)
                                withContext(Dispatchers.Main) {
                                    result.success(translated)
                                }
                            } catch (e: Exception) {
                                withContext(Dispatchers.Main) {
                                    result.error(
                                        "MLKIT_TRANSLATE_ERROR",
                                        e.message ?: "On-device translation failed",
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

    private suspend fun runMlKitTranslation(
        text: String,
        sourceName: String,
        targetName: String,
    ): String {
        val targetCode = languageNameToMlKitCode(targetName)
            ?: throw IllegalArgumentException("Unsupported target language: $targetName")

        val sourceCode = if (sourceName.equals("Auto", ignoreCase = true)) {
            val identifier = LanguageIdentification.getClient()
            try {
                val detected = identifier.identifyLanguage(text).awaitResult()
                if (detected == "und") {
                    if (targetCode == TranslateLanguage.ENGLISH) {
                        TranslateLanguage.FRENCH
                    } else {
                        TranslateLanguage.ENGLISH
                    }
                } else {
                    TranslateLanguage.fromLanguageTag(detected) ?: TranslateLanguage.ENGLISH
                }
            } finally {
                identifier.close()
            }
        } else {
            languageNameToMlKitCode(sourceName)
                ?: throw IllegalArgumentException("Unsupported source language: $sourceName")
        }

        if (sourceCode == targetCode) {
            return text
        }

        val options = TranslatorOptions.Builder()
            .setSourceLanguage(sourceCode)
            .setTargetLanguage(targetCode)
            .build()
        val translator = Translation.getClient(options)
        try {
            val conditions = DownloadConditions.Builder().build()
            translator.downloadModelIfNeeded(conditions).awaitResult()
            return translator.translate(text).awaitResult()
        } finally {
            translator.close()
        }
    }

    private fun languageNameToMlKitCode(name: String): String? {
        return when (name.trim().lowercase()) {
            "french", "français", "fr" -> TranslateLanguage.FRENCH
            "english", "anglais", "en" -> TranslateLanguage.ENGLISH
            "spanish", "espagnol", "es" -> TranslateLanguage.SPANISH
            "german", "allemand", "de" -> TranslateLanguage.GERMAN
            "japanese", "japonais", "ja" -> TranslateLanguage.JAPANESE
            "chinese", "chinois", "zh" -> TranslateLanguage.CHINESE
            "italian", "italien", "it" -> TranslateLanguage.ITALIAN
            "portuguese", "portugais", "pt" -> TranslateLanguage.PORTUGUESE
            "dutch", "néerlandais", "nl" -> TranslateLanguage.DUTCH
            "korean", "coréen", "ko" -> TranslateLanguage.KOREAN
            "arabic", "arabe", "ar" -> TranslateLanguage.ARABIC
            "russian", "russe", "ru" -> TranslateLanguage.RUSSIAN
            "polish", "polonais", "pl" -> TranslateLanguage.POLISH
            "turkish", "turc", "tr" -> TranslateLanguage.TURKISH
            else -> TranslateLanguage.fromLanguageTag(name.trim().lowercase())
        }
    }

    private suspend fun <T> Task<T>.awaitResult(): T =
        suspendCancellableCoroutine { cont ->
            addOnSuccessListener { value ->
                if (cont.isActive) cont.resume(value)
            }
            addOnFailureListener { exc ->
                if (cont.isActive) cont.resumeWithException(exc)
            }
            addOnCanceledListener {
                if (cont.isActive) cont.cancel()
            }
        }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }
}
