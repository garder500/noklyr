package com.noklyr.noklyr

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.View
import androidx.camera.mlkit.vision.MlKitAnalyzer
import androidx.camera.view.CameraController
import androidx.camera.view.LifecycleCameraController
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.chinese.ChineseTextRecognizerOptions
import com.google.mlkit.vision.text.japanese.JapaneseTextRecognizerOptions
import com.google.mlkit.vision.text.korean.KoreanTextRecognizerOptions
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * Live OCR for Translate Pro: CameraX preview + ML Kit text recognition on
 * frames. Recognized blocks are sent, normalized to the preview size, on the
 * `com.noklyr.app/live_ocr` EventChannel; Flutter draws the translations.
 */
object LiveOcrHub {
    @Volatile var sink: EventChannel.EventSink? = null
    @Volatile var current: LiveOcrPlatformView? = null
    @Volatile var paused = false

    val streamHandler = object : EventChannel.StreamHandler {
        override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
            sink = events
        }

        override fun onCancel(arguments: Any?) {
            sink = null
        }
    }
}

class LiveOcrViewFactory(private val owner: LifecycleOwner) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val script = (args as? Map<*, *>)?.get("script")?.toString() ?: "latin"
        return LiveOcrPlatformView(context, owner, script)
    }
}

class LiveOcrPlatformView(
    context: Context,
    private val owner: LifecycleOwner,
    script: String,
) : PlatformView {

    private val previewView = PreviewView(context).apply {
        // TextureView: reliable inside Flutter platform views.
        implementationMode = PreviewView.ImplementationMode.COMPATIBLE
        scaleType = PreviewView.ScaleType.FILL_CENTER
    }
    private val controller = LifecycleCameraController(context)
    private val main = Handler(Looper.getMainLooper())
    private var recognizer: TextRecognizer? = null
    private var lastSent = 0L

    init {
        LiveOcrHub.current = this
        LiveOcrHub.paused = false
        setScript(script)
        controller.setEnabledUseCases(CameraController.IMAGE_ANALYSIS)
        previewView.controller = controller
        controller.bindToLifecycle(owner)
    }

    fun setScript(script: String) {
        val ctx = previewView.context
        recognizer?.close()
        val rec = when (script.lowercase()) {
            "japanese" -> TextRecognition.getClient(JapaneseTextRecognizerOptions.Builder().build())
            "chinese" -> TextRecognition.getClient(ChineseTextRecognizerOptions.Builder().build())
            "korean" -> TextRecognition.getClient(KoreanTextRecognizerOptions.Builder().build())
            else -> TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        }
        recognizer = rec
        controller.clearImageAnalysisAnalyzer()
        controller.setImageAnalysisAnalyzer(
            ContextCompat.getMainExecutor(ctx),
            MlKitAnalyzer(
                listOf(rec),
                CameraController.COORDINATE_SYSTEM_VIEW_REFERENCED,
                ContextCompat.getMainExecutor(ctx),
            ) { result ->
                if (LiveOcrHub.paused) return@MlKitAnalyzer
                val now = System.currentTimeMillis()
                if (now - lastSent < 280) return@MlKitAnalyzer // ~3.5 updates/s
                lastSent = now
                val text = result.getValue(rec) ?: return@MlKitAnalyzer
                val w = previewView.width.coerceAtLeast(1).toDouble()
                val h = previewView.height.coerceAtLeast(1).toDouble()
                val blocks = text.textBlocks.mapNotNull { b ->
                    val r = b.boundingBox ?: return@mapNotNull null
                    mapOf(
                        "text" to b.text,
                        "lines" to b.lines.size,
                        "l" to r.left / w,
                        "t" to r.top / h,
                        "r" to r.right / w,
                        "b" to r.bottom / h,
                    )
                }
                LiveOcrHub.sink?.success(blocks)
            },
        )
    }

    fun setTorch(on: Boolean) {
        try { controller.enableTorch(on) } catch (e: Exception) { Log.w("NoklyrLiveOcr", "torch: $e") }
    }

    override fun getView(): View = previewView

    override fun dispose() {
        main.post {
            try { controller.clearImageAnalysisAnalyzer() } catch (_: Exception) {}
            try { controller.unbind() } catch (_: Exception) {}
            recognizer?.close()
            recognizer = null
        }
        if (LiveOcrHub.current === this) LiveOcrHub.current = null
    }
}
