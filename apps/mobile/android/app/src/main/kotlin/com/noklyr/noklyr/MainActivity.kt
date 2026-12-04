package com.noklyr.noklyr

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.DownloadManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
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
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Locale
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
    companion object {
        private const val REQ_AUDIO_PERMISSION = 4101
        private const val REQ_CAMERA_CAPTURE = 4102
        private const val REQ_CAMERA_PERMISSION = 4103
        private const val REQ_LOCATION_PERMISSION = 4104
    }

    private val aiCoreChannelName = "com.noklyr.app/aicore"
    private val webViewChannelName = "com.noklyr.app/webview"
    private val mlKitChannelName = "com.noklyr.app/mlkit"
    private val voiceChannelName = "com.noklyr.app/voice"
    private val localLlmChannelName = "com.noklyr.app/local_llm"

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private lateinit var webViewBridge: WebViewBridge
    private lateinit var mlKitBridge: MlKitNativeBridge
    private lateinit var localLlmBridge: LocalLlmBridge

    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var speechRecognizer: SpeechRecognizer? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    private var pendingVoiceResult: MethodChannel.Result? = null
    private var pendingVoiceLocale: String = "fr-FR"
    private var pendingVoiceAllowedLocales: ArrayList<String>? = null
    private var pendingSpeakResult: MethodChannel.Result? = null
    private var pendingCameraResult: MethodChannel.Result? = null
    private var pendingCameraFile: File? = null
    private var pendingLocationResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        webViewBridge = WebViewBridge(applicationContext)
        mlKitBridge = MlKitNativeBridge(applicationContext)
        localLlmBridge = LocalLlmBridge(applicationContext)

        tts = TextToSpeech(applicationContext) { status ->
            ttsReady = status == TextToSpeech.SUCCESS
            if (ttsReady) {
                tts?.setOnUtteranceProgressListener(
                    object : UtteranceProgressListener() {
                        override fun onStart(utteranceId: String?) = Unit
                        override fun onDone(utteranceId: String?) {
                            mainHandler.post {
                                pendingSpeakResult?.success(true)
                                pendingSpeakResult = null
                            }
                        }

                        @Deprecated("Deprecated in Java")
                        override fun onError(utteranceId: String?) {
                            mainHandler.post {
                                pendingSpeakResult?.success(false)
                                pendingSpeakResult = null
                            }
                        }

                        override fun onError(utteranceId: String?, errorCode: Int) {
                            mainHandler.post {
                                pendingSpeakResult?.success(false)
                                pendingSpeakResult = null
                            }
                        }
                    },
                )
            }
        }

        // 1. AICore + ML Kit On-Device Translation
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
                            withContext(Dispatchers.Main) { result.success(available) }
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
                                withContext(Dispatchers.Main) { result.success(translated) }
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

        // 2. Headless WebView (JS Scraping + Dynamic JS Sandbox)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, webViewChannelName)
            .setMethodCallHandler { call, result ->
                webViewBridge.handle(call, result)
            }

        // 3. ML Kit Vision / NLP + Native Camera Capture + QR Generation
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, mlKitChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "ocrFromFile" -> {
                        val path = call.argument<String>("path")
                        val script = call.argument<String>("script") ?: "latin"
                        if (path.isNullOrBlank()) {
                            result.error("INVALID_ARG", "path is required", null)
                            return@setMethodCallHandler
                        }
                        scope.launch {
                            try {
                                val out = mlKitBridge.ocrFromFile(path, script)
                                withContext(Dispatchers.Main) { result.success(out) }
                            } catch (e: Exception) {
                                withContext(Dispatchers.Main) {
                                    result.error("OCR_ERROR", e.message ?: "OCR failed", null)
                                }
                            }
                        }
                    }

                    "scanBarcodeFromFile" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("INVALID_ARG", "path is required", null)
                            return@setMethodCallHandler
                        }
                        scope.launch {
                            try {
                                val out = mlKitBridge.scanBarcodeFromFile(path)
                                withContext(Dispatchers.Main) { result.success(out) }
                            } catch (e: Exception) {
                                withContext(Dispatchers.Main) {
                                    result.error("BARCODE_ERROR", e.message ?: "Scan failed", null)
                                }
                            }
                        }
                    }

                    "extractEntities" -> {
                        val text = call.argument<String>("text")
                        if (text.isNullOrBlank()) {
                            result.success(emptyList<Map<String, Any?>>())
                            return@setMethodCallHandler
                        }
                        scope.launch {
                            try {
                                val out = mlKitBridge.extractEntities(text)
                                withContext(Dispatchers.Main) { result.success(out) }
                            } catch (e: Exception) {
                                withContext(Dispatchers.Main) {
                                    result.error("ENTITY_ERROR", e.message ?: "Extraction failed", null)
                                }
                            }
                        }
                    }

                    "generateQrPng" -> {
                        val content = call.argument<String>("content") ?: ""
                        val size = call.argument<Int>("size") ?: 512
                        if (content.isBlank()) {
                            result.error("INVALID_ARG", "content is required", null)
                            return@setMethodCallHandler
                        }
                        scope.launch {
                            try {
                                val bytes = mlKitBridge.generateQrPng(content, size)
                                withContext(Dispatchers.Main) { result.success(bytes) }
                            } catch (e: Exception) {
                                withContext(Dispatchers.Main) {
                                    result.error("QR_ERROR", e.message ?: "QR generation failed", null)
                                }
                            }
                        }
                    }

                    "capturePhoto" -> {
                        if (pendingCameraResult != null) {
                            result.error("BUSY", "Camera capture already in progress", null)
                            return@setMethodCallHandler
                        }
                        pendingCameraResult = result
                        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA)
                            != PackageManager.PERMISSION_GRANTED
                        ) {
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.CAMERA),
                                REQ_CAMERA_PERMISSION,
                            )
                        } else {
                            launchCameraCapture()
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        // 4. Native Voice (SpeechRecognizer STT + Auto Multi-Lang + TextToSpeech TTS) & Location
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, voiceChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "listenOnce" -> {
                        val locale = call.argument<String>("locale") ?: "fr-FR"
                        val allowed = call.argument<List<String>>("allowedLocales")
                        if (pendingVoiceResult != null) {
                            result.error("BUSY", "Already listening", null)
                            return@setMethodCallHandler
                        }
                        pendingVoiceResult = result
                        pendingVoiceLocale = locale
                        pendingVoiceAllowedLocales =
                            if (allowed != null && allowed.isNotEmpty()) ArrayList(allowed) else null
                        if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO)
                            != PackageManager.PERMISSION_GRANTED
                        ) {
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.RECORD_AUDIO),
                                REQ_AUDIO_PERMISSION,
                            )
                        } else {
                            startSpeechRecognition(
                                localeTag = locale,
                                allowedLocales = pendingVoiceAllowedLocales,
                                retryOnDisconnect = true,
                            )
                        }
                    }

                    "identifyLanguage" -> {
                        val text = call.argument<String>("text") ?: ""
                        scope.launch {
                            val lang = try {
                                val idClient = LanguageIdentification.getClient()
                                try {
                                    idClient.identifyLanguage(text).awaitResult()
                                } finally {
                                    idClient.close()
                                }
                            } catch (_: Exception) {
                                "und"
                            }
                            withContext(Dispatchers.Main) { result.success(lang) }
                        }
                    }

                    "stopListening" -> {
                        try {
                            speechRecognizer?.cancel()
                        } catch (_: Exception) {}
                        pendingVoiceResult?.success("")
                        pendingVoiceResult = null
                        result.success(true)
                    }

                    "speak" -> {
                        val text = call.argument<String>("text") ?: ""
                        val localeTag = call.argument<String>("locale") ?: "en-US"
                        val waitDone = call.argument<Boolean>("waitForCompletion") ?: false
                        if (ttsReady && text.isNotBlank()) {
                            tts?.language = Locale.forLanguageTag(localeTag)
                            if (waitDone) {
                                pendingSpeakResult?.success(false)
                                pendingSpeakResult = result
                                tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "noklyr_tts_${System.currentTimeMillis()}")
                            } else {
                                tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "noklyr_tts")
                                result.success(true)
                            }
                        } else {
                            result.success(false)
                        }
                    }

                    "stopSpeaking" -> {
                        tts?.stop()
                        pendingSpeakResult?.success(false)
                        pendingSpeakResult = null
                        result.success(true)
                    }

                    "getLocation" -> {
                        if (pendingLocationResult != null) {
                            result.error("BUSY", "Location request already in progress", null)
                            return@setMethodCallHandler
                        }
                        pendingLocationResult = result
                        val fine = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.ACCESS_FINE_LOCATION,
                        ) == PackageManager.PERMISSION_GRANTED
                        val coarse = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.ACCESS_COARSE_LOCATION,
                        ) == PackageManager.PERMISSION_GRANTED
                        if (!fine && !coarse) {
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(
                                    Manifest.permission.ACCESS_FINE_LOCATION,
                                    Manifest.permission.ACCESS_COARSE_LOCATION,
                                ),
                                REQ_LOCATION_PERMISSION,
                            )
                        } else {
                            resolveCurrentLocation()
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        // 5. Google AI Edge / MediaPipe On-Device LLM (Gemma / Qwen `.task` / `.litertlm`)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, localLlmChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "generate" -> {
                        val modelPath = call.argument<String>("modelPath")
                        val prompt = call.argument<String>("prompt")
                        if (modelPath.isNullOrBlank() || prompt.isNullOrBlank()) {
                            result.error("INVALID_ARG", "modelPath and prompt are required", null)
                            return@setMethodCallHandler
                        }
                        scope.launch {
                            try {
                                val text = localLlmBridge.generate(modelPath, prompt)
                                withContext(Dispatchers.Main) { result.success(text) }
                            } catch (e: Exception) {
                                withContext(Dispatchers.Main) {
                                    result.error(
                                        "LOCAL_LLM_ERROR",
                                        e.message ?: "On-device LLM inference failed",
                                        null,
                                    )
                                }
                            }
                        }
                    }

                    "memoryInfo" -> {
                        scope.launch {
                            val info = try {
                                localLlmBridge.memorySnapshot()
                            } catch (e: Exception) {
                                mapOf("error" to (e.message ?: "memoryInfo failed"))
                            }
                            withContext(Dispatchers.Main) { result.success(info) }
                        }
                    }

                    "unload" -> {
                        scope.launch {
                            localLlmBridge.unload()
                            withContext(Dispatchers.Main) { result.success(true) }
                        }
                    }

                    "startDownload" -> {
                        val url = call.argument<String>("url")
                        val fileName = call.argument<String>("fileName")
                        val title = call.argument<String>("title") ?: fileName ?: "Noklyr Model"
                        val authHeader = call.argument<String>("authHeader")
                        if (url.isNullOrBlank() || fileName.isNullOrBlank()) {
                            result.error("INVALID_ARG", "url and fileName are required", null)
                            return@setMethodCallHandler
                        }
                        scope.launch {
                            try {
                                // Pre-resolve HuggingFace 302 redirect with Authorization header
                                // so Android DownloadManager downloads directly from the signed CDN URL.
                                var downloadUrl = url
                                var forwardAuth = authHeader
                                if (!authHeader.isNullOrBlank()) {
                                    val conn = (java.net.URL(url).openConnection() as java.net.HttpURLConnection).apply {
                                        instanceFollowRedirects = false
                                        requestMethod = "HEAD"
                                        setRequestProperty("Authorization", authHeader)
                                        connectTimeout = 12000
                                        readTimeout = 12000
                                    }
                                    try {
                                        val code = conn.responseCode
                                        if (code == 401 || code == 403) {
                                            withContext(Dispatchers.Main) {
                                                result.error(
                                                    "HF_AUTH_$code",
                                                    "HTTP $code: accept the Gemma license on HuggingFace for this repo first.",
                                                    null,
                                                )
                                            }
                                            return@launch
                                        }
                                        val loc = conn.getHeaderField("Location")
                                        if (code in 300..399 && !loc.isNullOrBlank()) {
                                            downloadUrl = loc
                                            forwardAuth = null
                                        }
                                    } finally {
                                        conn.disconnect()
                                    }
                                }

                                val dm = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
                                val extDir = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)
                                val modelsDir = File(extDir, "models").apply { mkdirs() }
                                val targetFile = File(modelsDir, fileName)
                                if (targetFile.exists()) targetFile.delete()

                                val req = DownloadManager.Request(Uri.parse(downloadUrl))
                                    .setTitle("Noklyr · $title")
                                    .setDescription("Downloading on-device AI model...")
                                    .setNotificationVisibility(
                                        DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED,
                                    )
                                    .setAllowedOverMetered(true)
                                    .setAllowedOverRoaming(true)
                                    .setDestinationInExternalFilesDir(
                                        this@MainActivity,
                                        Environment.DIRECTORY_DOWNLOADS,
                                        "models/$fileName",
                                    )
                                if (!forwardAuth.isNullOrBlank()) {
                                    req.addRequestHeader("Authorization", forwardAuth)
                                }
                                val id = dm.enqueue(req)
                                withContext(Dispatchers.Main) {
                                    result.success(
                                        mapOf(
                                            "downloadId" to id,
                                            "targetPath" to targetFile.absolutePath,
                                        ),
                                    )
                                }
                            } catch (e: Exception) {
                                withContext(Dispatchers.Main) {
                                    result.error("DOWNLOAD_ERROR", e.message ?: "Enqueue failed", null)
                                }
                            }
                        }
                    }

                    "queryDownload" -> {
                        val id = (call.argument<Number>("downloadId"))?.toLong()
                        if (id == null) {
                            result.error("INVALID_ARG", "downloadId required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val dm = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
                            val cursor = dm.query(DownloadManager.Query().setFilterById(id))
                            if (cursor != null && cursor.moveToFirst()) {
                                val statusInt = cursor.getInt(
                                    cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS),
                                )
                                val downloaded = cursor.getLong(
                                    cursor.getColumnIndexOrThrow(
                                        DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR,
                                    ),
                                )
                                val total = cursor.getLong(
                                    cursor.getColumnIndexOrThrow(
                                        DownloadManager.COLUMN_TOTAL_SIZE_BYTES,
                                    ),
                                )
                                val reason = cursor.getInt(
                                    cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_REASON),
                                )
                                cursor.close()
                                val statusStr = when (statusInt) {
                                    DownloadManager.STATUS_PENDING -> "pending"
                                    DownloadManager.STATUS_RUNNING -> "running"
                                    DownloadManager.STATUS_PAUSED -> "paused"
                                    DownloadManager.STATUS_SUCCESSFUL -> "successful"
                                    DownloadManager.STATUS_FAILED -> "failed"
                                    else -> "unknown"
                                }
                                result.success(
                                    mapOf(
                                        "status" to statusStr,
                                        "bytesDownloaded" to downloaded,
                                        "bytesTotal" to total,
                                        "reason" to reason,
                                    ),
                                )
                            } else {
                                cursor?.close()
                                result.success(mapOf("status" to "not_found"))
                            }
                        } catch (e: Exception) {
                            result.error("QUERY_ERROR", e.message ?: "Query failed", null)
                        }
                    }

                    "cancelDownload" -> {
                        val id = (call.argument<Number>("downloadId"))?.toLong()
                        if (id != null) {
                            val dm = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
                            dm.remove(id)
                        }
                        result.success(true)
                    }

                    "listDownloadedModels" -> {
                        val map = mutableMapOf<String, String>()
                        val extDir = File(
                            getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS),
                            "models",
                        )
                        if (extDir.exists()) {
                            extDir.listFiles()?.forEach { f ->
                                val lower = f.name.lowercase()
                                val isModel = lower.endsWith(".litertlm") || lower.endsWith(".task")
                                if (f.isFile && isModel && f.length() > 1024 * 1024) {
                                    map[f.name] = f.absolutePath
                                }
                            }
                        }
                        result.success(map)
                    }

                    "deleteDownloadedModel" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        scope.launch {
                            localLlmBridge.unload()
                            val f = File(path)
                            val name = f.name
                            val deleted = try {
                                if (f.exists()) f.delete() else true
                            } catch (_: Exception) {
                                false
                            }
                            // Clean up any matching XNNPack / MLDrift cache files in cacheDir and parent dir
                            listOfNotNull(cacheDir, f.parentFile).forEach { dir ->
                                try {
                                    dir.listFiles()?.forEach { c ->
                                        if (c.isFile && c.name != name && c.name.startsWith(name)) {
                                            c.delete()
                                        }
                                    }
                                } catch (_: Exception) {}
                            }
                            withContext(Dispatchers.Main) { result.success(deleted) }
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        // 5b. Real-time token streaming channel for Local On-Device LLM (Gemma / Qwen)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.noklyr.app/local_llm_stream")
            .setStreamHandler(
                object : EventChannel.StreamHandler {
                    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                        val map = arguments as? Map<*, *>
                        val modelPath = map?.get("modelPath")?.toString()
                        val prompt = map?.get("prompt")?.toString()
                        if (modelPath.isNullOrBlank() || prompt.isNullOrBlank() || events == null) {
                            events?.error("INVALID_ARG", "modelPath and prompt are required", null)
                            return
                        }
                        scope.launch {
                            try {
                                localLlmBridge.generateStream(modelPath, prompt) { chunk, done ->
                                    mainHandler.post {
                                        if (chunk.isNotEmpty()) {
                                            events.success(chunk)
                                        }
                                        if (done) {
                                            events.endOfStream()
                                        }
                                    }
                                }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    events.error(
                                        "LOCAL_LLM_ERROR",
                                        e.message ?: "On-device LLM streaming failed",
                                        null,
                                    )
                                }
                            }
                        }
                    }

                    override fun onCancel(arguments: Any?) = Unit
                },
            )
    }

    private fun launchCameraCapture() {
        try {
            val file = File(cacheDir, "noklyr_capture_${System.currentTimeMillis()}.jpg")
            pendingCameraFile = file
            val uri = FileProvider.getUriForFile(this, "${packageName}.fileprovider", file)
            val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
                putExtra(MediaStore.EXTRA_OUTPUT, uri)
                addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQ_CAMERA_CAPTURE)
        } catch (e: Exception) {
            pendingCameraResult?.error("CAMERA_ERROR", e.message ?: "Failed to launch camera", null)
            pendingCameraResult = null
            pendingCameraFile = null
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_CAMERA_CAPTURE) {
            val res = pendingCameraResult
            val file = pendingCameraFile
            pendingCameraResult = null
            pendingCameraFile = null
            if (resultCode == Activity.RESULT_OK && file != null && file.exists()) {
                res?.success(file.absolutePath)
            } else {
                res?.success(null)
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        when (requestCode) {
            REQ_AUDIO_PERMISSION -> {
                if (granted) {
                    startSpeechRecognition(
                        localeTag = pendingVoiceLocale,
                        allowedLocales = pendingVoiceAllowedLocales,
                        retryOnDisconnect = true,
                    )
                } else {
                    pendingVoiceResult?.error("PERMISSION_DENIED", "Microphone permission denied", null)
                    pendingVoiceResult = null
                }
            }

            REQ_CAMERA_PERMISSION -> {
                if (granted) {
                    launchCameraCapture()
                } else {
                    pendingCameraResult?.error("PERMISSION_DENIED", "Camera permission denied", null)
                    pendingCameraResult = null
                }
            }

            REQ_LOCATION_PERMISSION -> {
                if (granted) {
                    resolveCurrentLocation()
                } else {
                    pendingLocationResult?.error("PERMISSION_DENIED", "Location permission denied", null)
                    pendingLocationResult = null
                }
            }
        }
    }

    private fun startSpeechRecognition(
        localeTag: String,
        allowedLocales: ArrayList<String>? = null,
        retryOnDisconnect: Boolean = true,
    ) {
        if (!SpeechRecognizer.isRecognitionAvailable(this)) {
            pendingVoiceResult?.error("STT_UNAVAILABLE", "Speech recognition unavailable on this device", null)
            pendingVoiceResult = null
            return
        }
        try {
            speechRecognizer?.cancel()
            speechRecognizer?.destroy()
        } catch (_: Exception) {}

        speechRecognizer = SpeechRecognizer.createSpeechRecognizer(this).apply {
            setRecognitionListener(
                object : RecognitionListener {
                    override fun onReadyForSpeech(params: Bundle?) = Unit
                    override fun onBeginningOfSpeech() = Unit
                    override fun onRmsChanged(rmsdB: Float) = Unit
                    override fun onBufferReceived(buffer: ByteArray?) = Unit
                    override fun onEndOfSpeech() = Unit
                    override fun onPartialResults(partialResults: Bundle?) = Unit
                    override fun onEvent(eventType: Int, params: Bundle?) = Unit

                    override fun onError(error: Int) {
                        // Error 11 = ERROR_SERVER_DISCONNECTED: cleanly retry once after short delay
                        if (error == 11 && retryOnDisconnect && pendingVoiceResult != null) {
                            mainHandler.postDelayed({
                                if (pendingVoiceResult != null) {
                                    startSpeechRecognition(
                                        localeTag = localeTag,
                                        allowedLocales = allowedLocales,
                                        retryOnDisconnect = false,
                                    )
                                }
                            }, 250L)
                            return
                        }
                        if (error == SpeechRecognizer.ERROR_NO_MATCH ||
                            error == SpeechRecognizer.ERROR_SPEECH_TIMEOUT
                        ) {
                            pendingVoiceResult?.success("")
                            pendingVoiceResult = null
                            return
                        }
                        val msg = when (error) {
                            SpeechRecognizer.ERROR_AUDIO -> "Audio recording error"
                            SpeechRecognizer.ERROR_NETWORK -> "Network error during STT"
                            11 -> "Speech service reconnected — tap mic again"
                            else -> "Speech recognition error ($error)"
                        }
                        pendingVoiceResult?.error("STT_ERROR", msg, null)
                        pendingVoiceResult = null
                    }

                    override fun onResults(results: Bundle?) {
                        val matches = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        val text = matches?.firstOrNull()?.trim() ?: ""
                        pendingVoiceResult?.success(text)
                        pendingVoiceResult = null
                    }
                },
            )
        }

        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, localeTag)
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            if (Build.VERSION.SDK_INT >= 34 && allowedLocales != null && allowedLocales.size >= 2) {
                putExtra(RecognizerIntent.EXTRA_ENABLE_LANGUAGE_DETECTION, true)
                putStringArrayListExtra(
                    RecognizerIntent.EXTRA_LANGUAGE_DETECTION_ALLOWED_LANGUAGES,
                    allowedLocales,
                )
            }
        }
        speechRecognizer?.startListening(intent)
    }

    @SuppressLint("MissingPermission")
    private fun resolveCurrentLocation() {
        val res = pendingLocationResult
        pendingLocationResult = null
        try {
            val lm = getSystemService(Context.LOCATION_SERVICE) as LocationManager
            val providers = listOf(
                LocationManager.GPS_PROVIDER,
                LocationManager.NETWORK_PROVIDER,
                LocationManager.PASSIVE_PROVIDER,
            )
            var best: Location? = null
            for (p in providers) {
                val loc = try {
                    lm.getLastKnownLocation(p)
                } catch (_: Exception) {
                    null
                }
                if (loc != null && (best == null || loc.accuracy < best.accuracy)) {
                    best = loc
                }
            }
            if (best != null) {
                res?.success(
                    mapOf(
                        "lat" to best.latitude,
                        "lng" to best.longitude,
                        "accuracy" to best.accuracy.toDouble(),
                    ),
                )
            } else {
                res?.error("LOCATION_UNAVAILABLE", "No cached GPS fix available yet", null)
            }
        } catch (e: Exception) {
            res?.error("LOCATION_ERROR", e.message ?: "Location lookup failed", null)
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
        localLlmBridge.unload()
        speechRecognizer?.destroy()
        tts?.shutdown()
        scope.cancel()
        super.onDestroy()
    }
}
