package com.noklyr.noklyr

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.DownloadManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.location.Location
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import android.webkit.MimeTypeMap
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.util.Log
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
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.Locale
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext

class MainActivity : FlutterActivity() {
    companion object {
        /** Pending launches belong to the PROCESS, not to one activity view: a
         *  recreated activity (rotation, engine restart) must not lose the
         *  intent that started the app. */
        internal var pendingAssistLaunch: Map<String, Any?>? = null
        internal var pendingSharePayload: Map<String, Any?>? = null

        /** Dernier `noklyr://pair?...` reçu, tant que Dart ne l'a pas consommé. */
        internal var pendingDeepLink: String? = null

        private const val REQ_AUDIO_PERMISSION = 4101
        private const val REQ_CAMERA_CAPTURE = 4102
        private const val REQ_CAMERA_PERMISSION = 4103
        private const val REQ_LOCATION_PERMISSION = 4104
        private const val REQ_CAMERA_LIVE_PERMISSION = 4105
        private const val REQ_CALENDAR_PERMISSION = 4106
        private const val REQ_WAKE_WORD_MIC = 4107
        private const val REQ_SAF_FOLDER = 4108
        private const val REQ_CONTACTS_PERMISSION = 4109
        private const val REQ_DEVICE_LOCATION_PERMISSION = 4110
        private const val REQ_HOTSPOT_PERMISSION = 4111

        const val ACTION_NOKLYR_ASSIST = "com.noklyr.app.ACTION_ASSIST"
        const val ACTION_NOKLYR_WAKE = "com.noklyr.app.ACTION_WAKE"
        const val EXTRA_TRAILING_COMMAND = "trailingCommand"
        const val EXTRA_AUTO_LISTEN = "autoListen"
    }

    private val aiCoreChannelName = "com.noklyr.app/aicore"
    private val webViewChannelName = "com.noklyr.app/webview"
    private val mlKitChannelName = "com.noklyr.app/mlkit"
    private val voiceChannelName = "com.noklyr.app/voice"
    private val localLlmChannelName = "com.noklyr.app/local_llm"
    private val mediaChannelName = "com.noklyr.app/media"
    private val agentBgChannelName = "com.noklyr.app/agent_bg"
    private val gameNetBgChannelName = "com.noklyr.app/game_net_bg"
    private val deviceHarnessChannelName = "com.noklyr.app/device_harness"
    private val wakeWordChannelName = "com.noklyr.app/wake_word"
    private val shareIntakeChannelName = "com.noklyr.app/share_intake"
    private val deepLinkChannelName = "com.noklyr.app/deeplink"
    private val gameNetP2pChannelName = "com.noklyr.app/game_net_p2p"
    private val gameNetHotspotChannelName = "com.noklyr.app/game_net_hotspot"
    private val gameNetMulticastChannelName = "com.noklyr.app/game_net_multicast"
    private val appUpdateChannelName = "com.noklyr.app/app_update"

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private lateinit var webViewBridge: WebViewBridge
    private lateinit var mlKitBridge: MlKitNativeBridge
    private lateinit var localLlmBridge: LocalLlmBridge
    private lateinit var deviceHarnessBridge: DeviceHarnessBridge
    private lateinit var gameNetP2pBridge: GameNetP2pBridge
    private lateinit var gameNetHotspotBridge: GameNetHotspotBridge
    private lateinit var gameNetMulticastBridge: GameNetMulticastBridge
    private var appUpdateBridge: AppUpdateBridge? = null

    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var speechRecognizer: SpeechRecognizer? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    private var pendingVoiceResult: MethodChannel.Result? = null
    private var pendingVoiceLocale: String = "fr-FR"
    private var pendingVoiceAllowedLocales: ArrayList<String>? = null
    /** When true, listenOnce answers a map {text, detectedLocale, confidence}. */
    private var pendingVoiceDetailed: Boolean = false
    private val dualSpeech by lazy { DualSpeechRecognizer(this) }
    private val whisper by lazy { WhisperEngine(this, scope) }
    private var lastDetectedLocale: String? = null
    private var lastDetectedConfidence: Int = -1
    private var pendingSpeakResult: MethodChannel.Result? = null
    private var pendingCameraResult: MethodChannel.Result? = null
    private var pendingLiveCameraPermission: MethodChannel.Result? = null
    private var pendingCameraFile: File? = null
    private var pendingLocationResult: MethodChannel.Result? = null
    private var pendingLocationFresh: Boolean = false
    private var pendingCalendarResult: MethodChannel.Result? = null
    private var pendingSafResult: MethodChannel.Result? = null
    private var pendingContactsResult: MethodChannel.Result? = null
    private var pendingDeviceLocationResult: MethodChannel.Result? = null
    private var pendingHotspotPermissionResult: MethodChannel.Result? = null
    private var wakeWordChannel: MethodChannel? = null
    private var pendingWakeEnableResult: MethodChannel.Result? = null
    private var pausedWakeWordForVoice = false
    private var shareIntakeChannel: MethodChannel? = null
    private var deepLinkChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleAssistOrWakeIntent(intent)
        handleShareIntent(intent)
        handleDeepLinkIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleAssistOrWakeIntent(intent)
        handleShareIntent(intent)
        handleDeepLinkIntent(intent)
    }

    /**
     * Appairage compagnon en USB : le PC lance
     * `adb shell am start -d "noklyr://pair?h=127.0.0.1&p=8765&t=…"`.
     * Le lien est aussi lu au démarrage à froid (pendingDeepLink).
     */
    private fun handleDeepLinkIntent(intent: Intent?) {
        val data = intent?.data ?: return
        if (!data.scheme.equals("noklyr", ignoreCase = true)) return
        if (!"pair".equals(data.host, ignoreCase = true)) return
        val url = data.toString()
        if (url.isBlank()) return
        pendingDeepLink = url
        // On NE vide PAS `pendingDeepLink` ici : au démarrage à froid, Dart
        // n'a pas encore posé son handler (l'engine existe avant `main()`), et
        // un invokeMethod sans écouteur répond « null » — vider à ce moment
        // perdait le lien. Dart consomme explicitement via `getPendingLink`.
        deepLinkChannel?.invokeMethod("onLink", mapOf("url" to url))
    }

    private fun handleAssistOrWakeIntent(intent: Intent?) {
        val action = intent?.action ?: return
        val source = when (action) {
            Intent.ACTION_ASSIST, ACTION_NOKLYR_ASSIST -> "assist"
            Intent.ACTION_VOICE_COMMAND -> "voice_command"
            ACTION_NOKLYR_WAKE -> "wake_word"
            else -> return
        }
        val command = intent.getStringExtra(EXTRA_TRAILING_COMMAND)?.trim().orEmpty()
        val autoListen = intent.getBooleanExtra(EXTRA_AUTO_LISTEN, command.isEmpty())
        val payload = mapOf<String, Any?>(
            "source" to source,
            "command" to command,
            "autoListen" to autoListen,
            "nonce" to System.currentTimeMillis(),
        )
        pendingAssistLaunch = payload
        wakeWordChannel?.let { ch ->
            mainHandler.post {
                // Fire-and-forget: the pending payload must survive until Dart
                // explicitly consumes it. Clearing it here loses the cold-start
                // trigger, because the Flutter listener is not attached yet and
                // the message is dropped.
                ch.invokeMethod("onAssistTriggered", payload)
            }
        }
    }

    private fun handleShareIntent(intent: Intent?) {
        if (intent == null) return
        if ((intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) return
        val action = intent.action ?: return
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return

        val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT)?.trim().orEmpty()
        val text = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim().orEmpty()
        val streamUris = mutableListOf<Uri>()
        if (action == Intent.ACTION_SEND) {
            val single = if (Build.VERSION.SDK_INT >= 33) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
            }
            if (single != null) streamUris.add(single)
        } else {
            val multi = if (Build.VERSION.SDK_INT >= 33) {
                intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
            }
            if (multi != null) streamUris.addAll(multi.filterNotNull())
        }

        if (subject.isEmpty() && text.isEmpty() && streamUris.isEmpty()) return

        scope.launch(Dispatchers.IO) {
            val maxBytes = 12 * 1024 * 1024
            val sharedDir = File(cacheDir, "shared").apply { mkdirs() }
            val filesList = mutableListOf<Map<String, Any?>>()

            for ((idx, uri) in streamUris.take(10).withIndex()) {
                try {
                    val mimeRaw = contentResolver.getType(uri) ?: "application/octet-stream"
                    val displayName = resolveSharedDisplayName(uri, idx, mimeRaw)
                    val safeName = displayName.replace(Regex("[^a-zA-Z0-9._-]"), "_").take(80)
                    val rawBytes = readUriCappedBytes(uri, maxBytes) ?: continue
                    var finalBytes = rawBytes
                    var finalMime = mimeRaw
                    val isImage = mimeRaw.startsWith("image/", ignoreCase = true) ||
                        safeName.lowercase().let {
                            it.endsWith(".jpg") || it.endsWith(".jpeg") ||
                                it.endsWith(".png") || it.endsWith(".webp") || it.endsWith(".gif")
                        }

                    if (isImage && !mimeRaw.contains("gif", ignoreCase = true)) {
                        val (compressed, outMime) = compressImageBytes(rawBytes, 1280, 82)
                        finalBytes = compressed
                        if (!outMime.isNullOrEmpty()) finalMime = outMime
                    }

                    val outFile = File(sharedDir, "share_${System.currentTimeMillis()}_${idx}_$safeName")
                    outFile.writeBytes(finalBytes)
                    filesList.add(
                        mapOf(
                            "name" to displayName,
                            "mimeType" to finalMime,
                            "path" to outFile.absolutePath,
                            "isImage" to isImage,
                        ),
                    )
                } catch (e: Exception) {
                    Log.w("NoklyrShare", "Failed copying shared URI $uri: ${e.message}")
                }
            }

            if (subject.isEmpty() && text.isEmpty() && filesList.isEmpty()) return@launch
            val payload = mapOf<String, Any?>(
                "subject" to subject,
                "text" to text,
                "files" to filesList,
            )
            mainHandler.post {
                pendingSharePayload = payload
                shareIntakeChannel?.invokeMethod(
                    "onShareReceived",
                    payload,
                    object : MethodChannel.Result {
                        override fun success(result: Any?) {
                            if (pendingSharePayload == payload) {
                                pendingSharePayload = null
                            }
                        }

                        override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) = Unit
                        override fun notImplemented() = Unit
                    },
                )
            }
        }
    }

    private fun resolveSharedDisplayName(uri: Uri, idx: Int, mime: String): String {
        try {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null,
            )?.use { c ->
                if (c.moveToFirst()) {
                    val name = c.getString(0)?.trim()
                    if (!name.isNullOrEmpty()) return name
                }
            }
        } catch (_: Exception) {}
        val seg = uri.lastPathSegment?.substringAfterLast('/')?.trim()
        if (!seg.isNullOrEmpty() && seg.contains('.')) return seg
        val ext = MimeTypeMap.getSingleton().getExtensionFromMimeType(mime) ?: "bin"
        return "shared_$idx.$ext"
    }

    private fun readUriCappedBytes(uri: Uri, maxBytes: Int): ByteArray? {
        return contentResolver.openInputStream(uri)?.use { input ->
            val out = ByteArrayOutputStream()
            val buf = ByteArray(16384)
            var total = 0
            while (true) {
                val n = input.read(buf)
                if (n <= 0) break
                total += n
                if (total > maxBytes) return null
                out.write(buf, 0, n)
            }
            out.toByteArray()
        }
    }

    private fun pauseWakeWordIfNeeded() {
        if (WakeWordService.isRunning && !WakeWordService.isPaused) {
            WakeWordService.pause(applicationContext)
            pausedWakeWordForVoice = true
        }
    }

    private fun resumeWakeWordIfPaused() {
        if (pausedWakeWordForVoice) {
            pausedWakeWordForVoice = false
            WakeWordService.resume(applicationContext)
        }
    }

    private fun compressImageBytes(
        bytes: ByteArray,
        maxDim: Int,
        quality: Int,
    ): Pair<ByteArray, String?> {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        val origW = bounds.outWidth
        val origH = bounds.outHeight
        if (origW <= 0 || origH <= 0) return Pair(bytes, null)

        val origMax = maxOf(origW, origH)
        var inSampleSize = 1
        while (origMax / (inSampleSize * 2) >= maxDim) {
            inSampleSize *= 2
        }

        val decodeOpts = BitmapFactory.Options().apply { this.inSampleSize = inSampleSize }
        val decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, decodeOpts)
            ?: return Pair(bytes, null)

        var scaled: Bitmap = decoded
        try {
            val w = decoded.width
            val h = decoded.height
            val curMax = maxOf(w, h)
            if (curMax > maxDim) {
                val ratio = maxDim.toFloat() / curMax.toFloat()
                val dstW = (w * ratio).toInt().coerceAtLeast(1)
                val dstH = (h * ratio).toInt().coerceAtLeast(1)
                scaled = Bitmap.createScaledBitmap(decoded, dstW, dstH, true)
            }
            val out = ByteArrayOutputStream()
            scaled.compress(Bitmap.CompressFormat.JPEG, quality.coerceIn(10, 95), out)
            val compressed = out.toByteArray()
            return if (compressed.isNotEmpty() && (compressed.size < bytes.size || origMax > maxDim)) {
                Pair(compressed, "image/jpeg")
            } else {
                Pair(bytes, null)
            }
        } finally {
            if (scaled !== decoded && !scaled.isRecycled) scaled.recycle()
            if (!decoded.isRecycled) decoded.recycle()
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Piper voices were removed (sherpa-onnx 2.x has no espeak frontend and
        // the 1.13 streaming callback crashed): free their files (~70 MB/voice).
        scope.launch {
            val piperDir = File(filesDir, "piper")
            if (piperDir.exists()) {
                piperDir.deleteRecursively()
                Log.i("NoklyrPiper", "removed leftover Piper voices")
            }
        }

        // Live OCR camera (Translate Pro "Live" mode): CameraX preview platform view.
        flutterEngine.platformViewsController.registry
            .registerViewFactory("noklyr/live_ocr_view", LiveOcrViewFactory(this))
        // Confined HTML5 extension UI WebView (https://noklyr.local/extensions/<slug>/ui/...).
        flutterEngine.platformViewsController.registry
            .registerViewFactory(
                "noklyr/extension_webview",
                ExtensionWebViewFactory(flutterEngine.dartExecutor.binaryMessenger),
            )
        appUpdateBridge = AppUpdateBridge(
            this,
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, appUpdateChannelName),
        )
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.noklyr.app/live_ocr")
            .setStreamHandler(LiveOcrHub.streamHandler)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.noklyr.app/live_ocr_ctl")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "ensureCameraPermission" -> {
                        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA)
                            == PackageManager.PERMISSION_GRANTED
                        ) {
                            result.success(true)
                        } else {
                            pendingLiveCameraPermission?.success(false)
                            pendingLiveCameraPermission = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.CAMERA),
                                REQ_CAMERA_LIVE_PERMISSION,
                            )
                        }
                    }
                    "setScript" -> {
                        LiveOcrHub.current?.setScript(call.argument<String>("script") ?: "latin")
                        result.success(true)
                    }
                    "setTorch" -> {
                        LiveOcrHub.current?.setTorch(call.argument<Boolean>("on") ?: false)
                        result.success(true)
                    }
                    "setPaused" -> {
                        LiveOcrHub.paused = call.argument<Boolean>("paused") ?: false
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, mediaChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "compressImage" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null || bytes.isEmpty()) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        val maxDim = (call.argument<Number>("maxDim")?.toInt() ?: 1280).coerceIn(128, 4096)
                        val quality = (call.argument<Number>("quality")?.toInt() ?: 82).coerceIn(10, 95)
                        scope.launch(Dispatchers.Default) {
                            try {
                                val (outBytes, outMime) = compressImageBytes(bytes, maxDim, quality)
                                mainHandler.post {
                                    result.success(
                                        mapOf(
                                            "bytes" to outBytes,
                                            "mimeType" to outMime,
                                        ),
                                    )
                                }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("COMPRESS_ERROR", e.message ?: "Image compression failed", null)
                                }
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        val webViewChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, webViewChannelName)
        webViewBridge = WebViewBridge(applicationContext, webViewChannel) { this }
        mlKitBridge = MlKitNativeBridge(applicationContext)
        localLlmBridge = LocalLlmBridge(applicationContext)
        deviceHarnessBridge = DeviceHarnessBridge(applicationContext, scope, mlKitBridge)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, deviceHarnessChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestCalendarPermissions" -> {
                        val readOk = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.READ_CALENDAR,
                        ) == PackageManager.PERMISSION_GRANTED
                        val writeOk = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.WRITE_CALENDAR,
                        ) == PackageManager.PERMISSION_GRANTED
                        if (readOk && writeOk) {
                            result.success(mapOf("read" to true, "write" to true))
                        } else {
                            pendingCalendarResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(
                                    Manifest.permission.READ_CALENDAR,
                                    Manifest.permission.WRITE_CALENDAR,
                                ),
                                REQ_CALENDAR_PERMISSION,
                            )
                        }
                    }

                    "requestContactsPermissions" -> {
                        val readOk = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.READ_CONTACTS,
                        ) == PackageManager.PERMISSION_GRANTED
                        val writeOk = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.WRITE_CONTACTS,
                        ) == PackageManager.PERMISSION_GRANTED
                        if (readOk && writeOk) {
                            result.success(mapOf("read" to true, "write" to true))
                        } else {
                            pendingContactsResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(
                                    Manifest.permission.READ_CONTACTS,
                                    Manifest.permission.WRITE_CONTACTS,
                                ),
                                REQ_CONTACTS_PERMISSION,
                            )
                        }
                    }

                    "requestLocationPermission" -> {
                        val granted = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.ACCESS_FINE_LOCATION,
                        ) == PackageManager.PERMISSION_GRANTED ||
                            ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.ACCESS_COARSE_LOCATION,
                            ) == PackageManager.PERMISSION_GRANTED
                        if (granted) {
                            result.success(mapOf("granted" to true))
                        } else {
                            pendingDeviceLocationResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(
                                    Manifest.permission.ACCESS_FINE_LOCATION,
                                    Manifest.permission.ACCESS_COARSE_LOCATION,
                                ),
                                REQ_DEVICE_LOCATION_PERMISSION,
                            )
                        }
                    }

                    "pickSafFolder" -> {
                        if (pendingSafResult != null) {
                            result.error("BUSY", "Un sélecteur de dossier SAF est déjà ouvert", null)
                            return@setMethodCallHandler
                        }
                        pendingSafResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                            addFlags(
                                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                                    Intent.FLAG_GRANT_PREFIX_URI_PERMISSION,
                            )
                        }
                        try {
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, REQ_SAF_FOLDER)
                        } catch (e: Exception) {
                            pendingSafResult = null
                            result.error("SAF_ERROR", e.message ?: "Impossible d'ouvrir SAF", null)
                        }
                    }

                    else -> deviceHarnessBridge.handle(call, result)
                }
            }

        gameNetP2pBridge = GameNetP2pBridge(applicationContext, scope)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, gameNetP2pChannelName)
            .setMethodCallHandler { call, result ->
                gameNetP2pBridge.handle(call, result)
            }

        gameNetHotspotBridge = GameNetHotspotBridge(applicationContext, scope)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, gameNetHotspotChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "requestPermissions") {
                    val needed = mutableListOf<String>()
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                        ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.NEARBY_WIFI_DEVICES,
                        ) != PackageManager.PERMISSION_GRANTED
                    ) {
                        needed.add(Manifest.permission.NEARBY_WIFI_DEVICES)
                    }
                    if (ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.ACCESS_FINE_LOCATION,
                        ) != PackageManager.PERMISSION_GRANTED
                    ) {
                        needed.add(Manifest.permission.ACCESS_FINE_LOCATION)
                    }
                    if (needed.isEmpty()) {
                        result.success(mapOf("granted" to true))
                    } else {
                        pendingHotspotPermissionResult?.success(mapOf("granted" to false))
                        pendingHotspotPermissionResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            needed.toTypedArray(),
                            REQ_HOTSPOT_PERMISSION,
                        )
                    }
                } else {
                    gameNetHotspotBridge.handle(call, result)
                }
            }

        gameNetMulticastBridge = GameNetMulticastBridge(applicationContext)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, gameNetMulticastChannelName)
            .setMethodCallHandler { call, result ->
                gameNetMulticastBridge.handle(call, result)
            }

        val wakeChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, wakeWordChannelName)
        wakeWordChannel = wakeChannel
        wakeChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getConfig" -> {
                    result.success(WakeWordService.getConfig(applicationContext))
                }

                "setPhrase" -> {
                    val phrase = call.argument<String>("phrase") ?: WakeWordService.DEFAULT_PHRASE
                    WakeWordService.savePhrase(applicationContext, phrase)
                    result.success(WakeWordService.getConfig(applicationContext))
                }

                "setEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    if (enabled) {
                        val hasMic = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.RECORD_AUDIO,
                        ) == PackageManager.PERMISSION_GRANTED
                        if (!hasMic) {
                            pendingWakeEnableResult?.success(WakeWordService.getConfig(applicationContext))
                            pendingWakeEnableResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.RECORD_AUDIO),
                                REQ_WAKE_WORD_MIC,
                            )
                        } else {
                            WakeWordService.saveEnabled(applicationContext, true)
                            WakeWordService.start(applicationContext)
                            result.success(WakeWordService.getConfig(applicationContext))
                        }
                    } else {
                        WakeWordService.saveEnabled(applicationContext, false)
                        WakeWordService.stop(applicationContext)
                        result.success(WakeWordService.getConfig(applicationContext))
                    }
                }

                "consumePendingLaunch" -> {
                    // Never clear here: at cold start an early reader (a second
                    // isolate, a rebuilt shell) would swallow the launch and the
                    // UI would stay on Cockpit. Dart clears explicitly once the
                    // event has actually been handled.
                    result.success(pendingAssistLaunch)
                }

                "clearPendingLaunch" -> {
                    pendingAssistLaunch = null
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        }

        // Cold start: the assist intent is handled in onCreate, before this
        // channel exists, so nothing ever delivered it to Dart. Hand the
        // pending launch over now that Dart can receive it (the payload is
        // cleared so Dart's own consumePendingLaunch does not replay it).
        pendingAssistLaunch?.let { payload ->
            // Deliver, but keep the slot: Dart dedupes by nonce and clears
            // explicitly once handled (an early reader must not swallow it).
            wakeChannel.invokeMethod("onAssistTriggered", payload)
        }

        val shareCh = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, shareIntakeChannelName)
        shareIntakeChannel = shareCh
        shareCh.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumePendingShare" -> {
                    val payload = pendingSharePayload
                    pendingSharePayload = null
                    result.success(payload)
                }

                else -> result.notImplemented()
            }
        }

        // Same cold-start race for a share received while the app was dead.
        pendingSharePayload?.let { payload ->
            pendingSharePayload = null
            shareCh.invokeMethod("onShareReceived", payload)
        }

        val linkCh = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, deepLinkChannelName)
        deepLinkChannel = linkCh
        linkCh.setMethodCallHandler { call, result ->
            when (call.method) {
                "getPendingLink" -> {
                    val url = pendingDeepLink
                    pendingDeepLink = null
                    result.success(url)
                }

                else -> result.notImplemented()
            }
        }
        pendingDeepLink?.let { url ->
            pendingDeepLink = null
            linkCh.invokeMethod("onLink", mapOf("url" to url))
        }

        val agentBgChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, agentBgChannelName)
        AgentForegroundService.onStopRequested = {
            mainHandler.post {
                agentBgChannel.invokeMethod("onStopRequested", null)
            }
        }
        AgentForegroundService.onApprovalDecision = { approvalMsgId, approved ->
            mainHandler.post {
                agentBgChannel.invokeMethod(
                    "onApprovalDecision",
                    mapOf(
                        "approvalMessageId" to approvalMsgId,
                        "approved" to approved,
                    ),
                )
            }
        }
        agentBgChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val title = call.argument<String>("title") ?: "Noklyr Agent"
                    val status = call.argument<String>("status") ?: "Réflexion en cours…"
                    AgentForegroundService.startOrUpdate(applicationContext, title, status)
                    result.success(true)
                }
                "update" -> {
                    if (AgentForegroundService.isRunning) {
                        val title = call.argument<String>("title") ?: "Noklyr Agent"
                        val status = call.argument<String>("status") ?: "Réflexion en cours…"
                        AgentForegroundService.startOrUpdate(applicationContext, title, status)
                    }
                    result.success(true)
                }
                "stop" -> {
                    AgentForegroundService.stop(applicationContext)
                    result.success(true)
                }
                "showApproval" -> {
                    val msgId = call.argument<String>("approvalMessageId") ?: ""
                    val title = call.argument<String>("title") ?: "Approbation requise"
                    val body = call.argument<String>("body") ?: ""
                    AgentForegroundService.showApprovalNotification(applicationContext, msgId, title, body)
                    result.success(true)
                }
                "cancelApproval" -> {
                    AgentForegroundService.cancelApprovalNotification(applicationContext)
                    result.success(true)
                }
                "isRunning" -> {
                    result.success(AgentForegroundService.isRunning)
                }
                else -> result.notImplemented()
            }
        }

        val gameNetBgChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, gameNetBgChannelName)
        GameNetForegroundService.onStopRequested = {
            mainHandler.post {
                gameNetBgChannel.invokeMethod("onStopRequested", null)
            }
        }
        gameNetBgChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val title = call.argument<String>("title") ?: "Partie hébergée"
                    val status = call.argument<String>("status") ?: "Relais actif en arrière-plan"
                    GameNetForegroundService.startOrUpdate(applicationContext, title, status)
                    result.success(true)
                }
                "update" -> {
                    if (GameNetForegroundService.isRunning) {
                        val title = call.argument<String>("title") ?: "Partie hébergée"
                        val status = call.argument<String>("status") ?: "Relais actif en arrière-plan"
                        GameNetForegroundService.startOrUpdate(applicationContext, title, status)
                    }
                    result.success(true)
                }
                "stop" -> {
                    GameNetForegroundService.stop(applicationContext)
                    result.success(true)
                }
                "isRunning" -> {
                    result.success(GameNetForegroundService.isRunning)
                }
                "shareText" -> {
                    val text = call.argument<String>("text").orEmpty()
                    val subject = call.argument<String>("subject").orEmpty()
                    if (text.isBlank()) {
                        result.success(false)
                    } else {
                        val sendIntent = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, text)
                            if (subject.isNotBlank()) {
                                putExtra(Intent.EXTRA_SUBJECT, subject)
                            }
                        }
                        val chooserTitle = subject.ifBlank { "Partager l'invitation" }
                        startActivity(Intent.createChooser(sendIntent, chooserTitle))
                        result.success(true)
                    }
                }
                else -> result.notImplemented()
            }
        }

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

        // 2. Headless WebView (JS Scraping + Dynamic JS Sandbox + Code Mode)
        webViewChannel.setMethodCallHandler { call, result ->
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
                                val trace = e.stackTraceToString()
                                Log.e("NoklyrOCR", "ocrFromFile failed (script=$script)\n$trace")
                                withContext(Dispatchers.Main) {
                                    result.error("OCR_ERROR", e.message ?: "OCR failed", trace)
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
                        pendingVoiceDetailed = call.argument<Boolean>("detailed") ?: false
                        lastDetectedLocale = null
                        lastDetectedConfidence = -1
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
                            pauseWakeWordIfNeeded()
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
                            } catch (e: Exception) {
                                Log.e("NoklyrLangId", "identifyLanguage failed\n${e.stackTraceToString()}")
                                "und"
                            }
                            Log.i("NoklyrLangId", "identify \"${text.take(60)}\" -> $lang")
                            withContext(Dispatchers.Main) { result.success(lang) }
                        }
                    }

                    "stopListening" -> {
                        try {
                            speechRecognizer?.cancel()
                        } catch (_: Exception) {}
                        deliverVoice("")
                        result.success(true)
                    }

                    "listenDual" -> {
                        val a = call.argument<String>("localeA") ?: "fr-FR"
                        val b = call.argument<String>("localeB") ?: "en-US"
                        if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO)
                            != PackageManager.PERMISSION_GRANTED
                        ) {
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.RECORD_AUDIO),
                                REQ_AUDIO_PERMISSION,
                            )
                            result.error("PERMISSION_DENIED", "Microphone permission required", null)
                            return@setMethodCallHandler
                        }
                        pauseWakeWordIfNeeded()
                        scope.launch {
                            try {
                                val out = dualSpeech.listenDual(a, b)
                                withContext(Dispatchers.Main) { result.success(out) }
                            } catch (e: Exception) {
                                Log.e("NoklyrSTT", "listenDual failed\n${e.stackTraceToString()}")
                                withContext(Dispatchers.Main) {
                                    result.error("STT_DUAL_ERROR", e.message ?: "Dual listen failed", null)
                                }
                            } finally {
                                withContext(Dispatchers.Main) { resumeWakeWordIfPaused() }
                            }
                        }
                    }

                    "stopDual" -> {
                        dualSpeech.stop()
                        result.success(true)
                    }

                    "identifyPossibleLanguages" -> {
                        val text = call.argument<String>("text") ?: ""
                        scope.launch {
                            val out = try {
                                val idClient = LanguageIdentification.getClient(
                                    com.google.mlkit.nl.languageid.LanguageIdentificationOptions.Builder()
                                        .setConfidenceThreshold(0.01f)
                                        .build(),
                                )
                                try {
                                    idClient.identifyPossibleLanguages(text).awaitResult().map {
                                        mapOf("lang" to it.languageTag, "p" to it.confidence.toDouble())
                                    }
                                } finally {
                                    idClient.close()
                                }
                            } catch (e: Exception) {
                                Log.e("NoklyrLangId", "identifyPossibleLanguages failed: $e")
                                emptyList<Map<String, Any>>()
                            }
                            withContext(Dispatchers.Main) { result.success(out) }
                        }
                    }

                    "whisperStatus" -> result.success(whisper.status())

                    "whisperDownload" -> {
                        whisper.startDownload()
                        result.success(whisper.status())
                    }

                    "whisperDelete" -> {
                        scope.launch {
                            whisper.delete()
                            withContext(Dispatchers.Main) { result.success(true) }
                        }
                    }

                    "whisperRelease" -> {
                        scope.launch {
                            whisper.release()
                            withContext(Dispatchers.Main) { result.success(true) }
                        }
                    }

                    "listenWhisper" -> {
                        if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO)
                            != PackageManager.PERMISSION_GRANTED
                        ) {
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.RECORD_AUDIO),
                                REQ_AUDIO_PERMISSION,
                            )
                            result.error("PERMISSION_DENIED", "Microphone permission required", null)
                            return@setMethodCallHandler
                        }
                        pauseWakeWordIfNeeded()
                        scope.launch {
                            try {
                                val out = whisper.listen { dualSpeech.recordUtterance() }
                                withContext(Dispatchers.Main) { result.success(out) }
                            } catch (e: Exception) {
                                Log.e("NoklyrWhisper", "listen failed\n${e.stackTraceToString()}")
                                withContext(Dispatchers.Main) {
                                    result.error("WHISPER_ERROR", e.message ?: "Whisper failed", null)
                                }
                            } finally {
                                withContext(Dispatchers.Main) { resumeWakeWordIfPaused() }
                            }
                        }
                    }

                    "whisperForceLast" -> {
                        val lang = call.argument<String>("language") ?: "en"
                        scope.launch {
                            try {
                                val out = whisper.forceLast(lang)
                                withContext(Dispatchers.Main) { result.success(out) }
                            } catch (e: Exception) {
                                withContext(Dispatchers.Main) {
                                    result.error("WHISPER_ERROR", e.message ?: "Whisper failed", null)
                                }
                            }
                        }
                    }

                    "speechProbe" -> {
                        runSpeechProbe(
                            call.argument<List<String>>("locales") ?: listOf("fr-FR", "en-US"),
                            result,
                        )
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
                        pendingLocationFresh = call.argument<Boolean>("fresh") ?: false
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
                            resolveCurrentLocation(pendingLocationFresh)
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
                    // Current generation; cancelled when Dart cancels the subscription
                    // (Stop button, sub-call cut at N chars, screen closed).
                    private var job: Job? = null
                    @Volatile private var cancelled = false

                    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                        val map = arguments as? Map<*, *>
                        val modelPath = map?.get("modelPath")?.toString()
                        val prompt = map?.get("prompt")?.toString()
                        if (modelPath.isNullOrBlank() || prompt.isNullOrBlank() || events == null) {
                            events?.error("INVALID_ARG", "modelPath and prompt are required", null)
                            return
                        }
                        cancelled = false
                        job = scope.launch {
                            try {
                                localLlmBridge.generateStream(modelPath, prompt) { chunk, done ->
                                    mainHandler.post {
                                        if (cancelled) return@post
                                        if (chunk.isNotEmpty()) {
                                            events.success(chunk)
                                        }
                                        if (done) {
                                            events.endOfStream()
                                        }
                                    }
                                }
                            } catch (e: CancellationException) {
                                Log.i("NoklyrLLM", "local generation cancelled")
                            } catch (e: Exception) {
                                mainHandler.post {
                                    if (cancelled) return@post
                                    events.error(
                                        "LOCAL_LLM_ERROR",
                                        e.message ?: "On-device LLM streaming failed",
                                        null,
                                    )
                                }
                            }
                        }
                    }

                    override fun onCancel(arguments: Any?) {
                        cancelled = true
                        job?.cancel()
                        job = null
                    }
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

    override fun onResume() {
        super.onResume()
        appUpdateBridge?.onResume()
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (appUpdateBridge?.onActivityResult(requestCode, resultCode) == true) {
            return
        }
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
        } else if (requestCode == REQ_SAF_FOLDER) {
            val res = pendingSafResult
            pendingSafResult = null
            val treeUri = if (resultCode == Activity.RESULT_OK) data?.data else null
            val status = if (treeUri != null) {
                deviceHarnessBridge.registerSafTreeUri(treeUri)
            } else {
                deviceHarnessBridge.getPermissionsStatus()
            }
            res?.success(status)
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
                    pauseWakeWordIfNeeded()
                    startSpeechRecognition(
                        localeTag = pendingVoiceLocale,
                        allowedLocales = pendingVoiceAllowedLocales,
                        retryOnDisconnect = true,
                    )
                } else {
                    resumeWakeWordIfPaused()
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

            REQ_CAMERA_LIVE_PERMISSION -> {
                pendingLiveCameraPermission?.success(granted)
                pendingLiveCameraPermission = null
            }

            REQ_LOCATION_PERMISSION -> {
                if (granted) {
                    resolveCurrentLocation(pendingLocationFresh)
                } else {
                    pendingLocationResult?.error("PERMISSION_DENIED", "Location permission denied", null)
                    pendingLocationResult = null
                    pendingLocationFresh = false
                }
            }

            REQ_CALENDAR_PERMISSION -> {
                val readOk = ContextCompat.checkSelfPermission(
                    this,
                    Manifest.permission.READ_CALENDAR,
                ) == PackageManager.PERMISSION_GRANTED
                val writeOk = ContextCompat.checkSelfPermission(
                    this,
                    Manifest.permission.WRITE_CALENDAR,
                ) == PackageManager.PERMISSION_GRANTED
                pendingCalendarResult?.success(mapOf("read" to readOk, "write" to writeOk))
                pendingCalendarResult = null
            }

            REQ_WAKE_WORD_MIC -> {
                if (granted) {
                    WakeWordService.saveEnabled(applicationContext, true)
                    WakeWordService.start(applicationContext)
                } else {
                    WakeWordService.saveEnabled(applicationContext, false)
                }
                pendingWakeEnableResult?.success(WakeWordService.getConfig(applicationContext))
                pendingWakeEnableResult = null
            }

            REQ_CONTACTS_PERMISSION -> {
                val readOk = ContextCompat.checkSelfPermission(
                    this,
                    Manifest.permission.READ_CONTACTS,
                ) == PackageManager.PERMISSION_GRANTED
                val writeOk = ContextCompat.checkSelfPermission(
                    this,
                    Manifest.permission.WRITE_CONTACTS,
                ) == PackageManager.PERMISSION_GRANTED
                pendingContactsResult?.success(mapOf("read" to readOk, "write" to writeOk))
                pendingContactsResult = null
            }

            REQ_DEVICE_LOCATION_PERMISSION -> {
                val locOk = ContextCompat.checkSelfPermission(
                    this,
                    Manifest.permission.ACCESS_FINE_LOCATION,
                ) == PackageManager.PERMISSION_GRANTED ||
                    ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.ACCESS_COARSE_LOCATION,
                    ) == PackageManager.PERMISSION_GRANTED
                pendingDeviceLocationResult?.success(mapOf("granted" to locOk))
                pendingDeviceLocationResult = null
            }

            REQ_HOTSPOT_PERMISSION -> {
                val ok = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.NEARBY_WIFI_DEVICES,
                    ) == PackageManager.PERMISSION_GRANTED
                } else {
                    ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.ACCESS_FINE_LOCATION,
                    ) == PackageManager.PERMISSION_GRANTED
                }
                pendingHotspotPermissionResult?.success(mapOf("granted" to ok))
                pendingHotspotPermissionResult = null
            }
        }
    }

    /** Completes the pending listenOnce call (plain text or detailed map). */
    private fun deliverVoice(text: String) {
        resumeWakeWordIfPaused()
        val res = pendingVoiceResult ?: return
        pendingVoiceResult = null
        if (pendingVoiceDetailed) {
            res.success(
                mapOf(
                    "text" to text,
                    "detectedLocale" to lastDetectedLocale,
                    "confidence" to lastDetectedConfidence,
                ),
            )
        } else {
            res.success(text)
        }
    }

    /** Diagnostics: which recognizer is bound and what it supports (logged under NoklyrSTT). */
    private fun runSpeechProbe(locales: List<String>, result: MethodChannel.Result) {
        val info = mutableMapOf<String, Any?>(
            "sdk" to Build.VERSION.SDK_INT,
            "service" to Settings.Secure.getString(contentResolver, "voice_recognition_service"),
            "recognitionAvailable" to SpeechRecognizer.isRecognitionAvailable(this),
            "onDeviceAvailable" to
                (Build.VERSION.SDK_INT >= 31 && SpeechRecognizer.isOnDeviceRecognitionAvailable(this)),
        )
        if (Build.VERSION.SDK_INT < 33) {
            Log.i("NoklyrSTT", "probe $info")
            result.success(info)
            return
        }
        val recognizer = SpeechRecognizer.createSpeechRecognizer(this)
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, locales.firstOrNull() ?: "fr-FR")
        }
        var done = false
        fun finish(extra: Map<String, Any?>) {
            if (done) return
            done = true
            info.putAll(extra)
            Log.i("NoklyrSTT", "probe $info")
            try { recognizer.destroy() } catch (_: Exception) {}
            result.success(info)
        }
        try {
            recognizer.checkRecognitionSupport(
                intent,
                ContextCompat.getMainExecutor(this),
                object : RecognitionSupportCallback {
                    override fun onSupportResult(support: RecognitionSupport) {
                        finish(
                            mapOf(
                                "installedOnDevice" to support.installedOnDeviceLanguages,
                                "supportedOnDevice" to support.supportedOnDeviceLanguages,
                                "pendingOnDevice" to support.pendingOnDeviceLanguages,
                                "online" to support.onlineLanguages,
                            ),
                        )
                    }

                    override fun onError(error: Int) {
                        finish(mapOf("supportError" to error))
                    }
                },
            )
            mainHandler.postDelayed({ finish(mapOf("supportError" to "timeout")) }, 4000L)
        } catch (e: Exception) {
            finish(mapOf("supportError" to e.toString()))
        }
    }

    private fun startSpeechRecognition(
        localeTag: String,
        allowedLocales: ArrayList<String>? = null,
        retryOnDisconnect: Boolean = true,
    ) {
        if (!SpeechRecognizer.isRecognitionAvailable(this)) {
            resumeWakeWordIfPaused()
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
                        // Transient errors, retried once after a short delay:
                        // 11 = SERVER_DISCONNECTED, 5 = CLIENT (recognizer not ready
                        // right after TTS / previous session), 8 = RECOGNIZER_BUSY.
                        if ((error == 11 || error == SpeechRecognizer.ERROR_CLIENT ||
                                error == SpeechRecognizer.ERROR_RECOGNIZER_BUSY) &&
                            retryOnDisconnect && pendingVoiceResult != null
                        ) {
                            Log.w("NoklyrSTT", "transient error $error, retrying")
                            mainHandler.postDelayed({
                                if (pendingVoiceResult != null) {
                                    startSpeechRecognition(
                                        localeTag = localeTag,
                                        allowedLocales = allowedLocales,
                                        retryOnDisconnect = false,
                                    )
                                }
                            }, 400L)
                            return
                        }
                        if (error == SpeechRecognizer.ERROR_NO_MATCH ||
                            error == SpeechRecognizer.ERROR_SPEECH_TIMEOUT
                        ) {
                            deliverVoice("")
                            return
                        }
                        Log.w("NoklyrSTT", "onError $error")
                        val msg = when (error) {
                            SpeechRecognizer.ERROR_AUDIO -> "Audio recording error"
                            SpeechRecognizer.ERROR_NETWORK -> "Network error during STT"
                            11 -> "Speech service reconnected — tap mic again"
                            else -> "Speech recognition error ($error)"
                        }
                        resumeWakeWordIfPaused()
                        pendingVoiceResult?.error("STT_ERROR", msg, null)
                        pendingVoiceResult = null
                    }

                    override fun onResults(results: Bundle?) {
                        val matches = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        val text = matches?.firstOrNull()?.trim() ?: ""
                        Log.i(
                            "NoklyrSTT",
                            "onResults locale=$localeTag detected=$lastDetectedLocale " +
                                "conf=$lastDetectedConfidence text=\"$text\"",
                        )
                        deliverVoice(text)
                    }

                    // API 34+: called when EXTRA_ENABLE_LANGUAGE_DETECTION is honoured.
                    override fun onLanguageDetection(results: Bundle) {
                        lastDetectedLocale = results.getString(SpeechRecognizer.DETECTED_LANGUAGE)
                        lastDetectedConfidence =
                            results.getInt(SpeechRecognizer.LANGUAGE_DETECTION_CONFIDENCE_LEVEL, -1)
                        Log.i(
                            "NoklyrSTT",
                            "onLanguageDetection detected=$lastDetectedLocale conf=$lastDetectedConfidence " +
                                "top=${results.getStringArrayList(SpeechRecognizer.TOP_LOCALE_ALTERNATIVES)}",
                        )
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
                // Without this the transcript stays in localeTag even when another
                // allowed language is detected (EN speech transcribed "as French").
                putExtra(
                    RecognizerIntent.EXTRA_ENABLE_LANGUAGE_SWITCH,
                    RecognizerIntent.LANGUAGE_SWITCH_BALANCED,
                )
                putStringArrayListExtra(
                    RecognizerIntent.EXTRA_LANGUAGE_SWITCH_ALLOWED_LANGUAGES,
                    allowedLocales,
                )
            }
        }
        speechRecognizer?.startListening(intent)
    }

    @SuppressLint("MissingPermission")
    private fun resolveCurrentLocation(fresh: Boolean = false) {
        val res = pendingLocationResult ?: return
        pendingLocationResult = null
        pendingLocationFresh = false

        fun toLocationMap(loc: Location): Map<String, Any> {
            val map = mutableMapOf<String, Any>(
                "lat" to loc.latitude,
                "lng" to loc.longitude,
                "accuracy" to loc.accuracy.toDouble(),
            )
            if (loc.hasBearing()) {
                map["bearing"] = loc.bearing.toDouble()
            }
            if (loc.hasSpeed()) {
                map["speed"] = loc.speed.toDouble()
            }
            return map
        }

        try {
            val lm = getSystemService(Context.LOCATION_SERVICE) as LocationManager
            val providers = listOf(
                LocationManager.GPS_PROVIDER,
                LocationManager.NETWORK_PROVIDER,
                LocationManager.PASSIVE_PROVIDER,
            )
            val nowMs = System.currentTimeMillis()
            var bestLastKnown: Location? = null
            for (p in providers) {
                val loc = try {
                    lm.getLastKnownLocation(p)
                } catch (_: Exception) {
                    null
                } ?: continue
                val currentBest = bestLastKnown
                if (currentBest == null) {
                    bestLastKnown = loc
                } else {
                    val locRecent = (nowMs - loc.time) < 30_000L
                    val bestRecent = (nowMs - currentBest.time) < 30_000L
                    if (locRecent && !bestRecent) {
                        bestLastKnown = loc
                    } else if (locRecent == bestRecent && loc.accuracy < currentBest.accuracy) {
                        bestLastKnown = loc
                    }
                }
            }

            if (!fresh && bestLastKnown != null && (nowMs - bestLastKnown.time) < 15_000L) {
                res.success(toLocationMap(bestLastKnown))
                return
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val gpsEnabled = try { lm.isProviderEnabled(LocationManager.GPS_PROVIDER) } catch (_: Exception) { false }
                val netEnabled = try { lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER) } catch (_: Exception) { false }
                val provider = when {
                    gpsEnabled -> LocationManager.GPS_PROVIDER
                    netEnabled -> LocationManager.NETWORK_PROVIDER
                    else -> null
                }
                if (provider != null) {
                    val signal = CancellationSignal()
                    val handler = Handler(Looper.getMainLooper())
                    var completed = false
                    lateinit var timeoutRunnable: Runnable

                    fun finish(loc: Location?) {
                        if (completed) return
                        completed = true
                        handler.removeCallbacks(timeoutRunnable)
                        val chosen = loc ?: bestLastKnown
                        if (chosen != null) {
                            res.success(toLocationMap(chosen))
                        } else {
                            res.error("LOCATION_UNAVAILABLE", "No GPS fix available yet", null)
                        }
                    }

                    timeoutRunnable = Runnable {
                        signal.cancel()
                        finish(null)
                    }
                    handler.postDelayed(timeoutRunnable, 4000L)

                    lm.getCurrentLocation(provider, signal, mainExecutor) { loc ->
                        handler.post { finish(loc) }
                    }
                    return
                }
            }

            if (bestLastKnown != null) {
                res.success(toLocationMap(bestLastKnown))
            } else {
                res.error("LOCATION_UNAVAILABLE", "No cached GPS fix available yet", null)
            }
        } catch (e: Exception) {
            res.error("LOCATION_ERROR", e.message ?: "Location lookup failed", null)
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
            "vietnamese", "vietnamien", "vi" -> TranslateLanguage.VIETNAMESE
            "hindi", "hi" -> TranslateLanguage.HINDI
            "thai", "thaï", "th" -> TranslateLanguage.THAI
            "indonesian", "indonésien", "id" -> TranslateLanguage.INDONESIAN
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
        AgentForegroundService.onStopRequested = null
        AgentForegroundService.onApprovalDecision = null
        GameNetForegroundService.onStopRequested = null
        WakeWordService.onWakeDetected = null
        wakeWordChannel?.setMethodCallHandler(null)
        wakeWordChannel = null
        shareIntakeChannel?.setMethodCallHandler(null)
        shareIntakeChannel = null
        appUpdateBridge?.dispose()
        appUpdateBridge = null
        localLlmBridge.unload()
        speechRecognizer?.destroy()
        tts?.shutdown()
        scope.cancel()
        super.onDestroy()
    }
}
