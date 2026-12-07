package com.noklyr.noklyr

import android.annotation.SuppressLint
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.view.View
import android.webkit.ConsoleMessage
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.File
import org.json.JSONObject

class ExtensionWebViewFactory(private val messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val params = args as? Map<*, *> ?: emptyMap<Any?, Any?>()
        return ExtensionWebViewPlatformView(context, messenger, viewId, params)
    }
}

@SuppressLint("SetJavaScriptEnabled", "AddJavascriptInterface")
class ExtensionWebViewPlatformView(
    context: Context,
    messenger: BinaryMessenger,
    viewId: Int,
    params: Map<*, *>,
) : PlatformView {

    private val mainHandler = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "com.noklyr.app/extension_webview_$viewId")
    private val rawSlug = params["slug"]?.toString()?.trim().orEmpty()
    private val slug = rawSlug.replace(Regex("[^a-zA-Z0-9_-]"), "")
    private val workspaceFile = params["workspaceDir"]?.toString()?.takeIf { it.isNotBlank() }
        ?.let { File(it) }?.takeIf { it.exists() }
    private val jsPackagesFile = params["jsPackagesDir"]?.toString()?.takeIf { it.isNotBlank() }
        ?.let { File(it) }?.takeIf { it.exists() }
    private val allowedUiSubfolder = if (slug.isNotEmpty()) "/extensions/$slug/ui" else null

    private val webView = WebView(context).apply {
        val bg = (params["backgroundColor"] as? Number)?.toInt() ?: 0xFF0A0A0A.toInt()
        setBackgroundColor(bg)
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = false
        settings.allowFileAccess = false
        settings.allowContentAccess = false
        settings.cacheMode = WebSettings.LOAD_NO_CACHE
        settings.javaScriptCanOpenWindowsAutomatically = false
        settings.setSupportMultipleWindows(false)
        settings.useWideViewPort = true
        settings.loadWithOverviewMode = true
    }

    private var disposed = false

    init {
        webView.addJavascriptInterface(
            object {
                @JavascriptInterface
                fun postMessage(payloadJson: String) {
                    if (disposed) return
                    mainHandler.post {
                        if (!disposed) {
                            channel.invokeMethod("onMessage", payloadJson)
                        }
                    }
                }
            },
            "NoklyrExtNative",
        )

        webView.webChromeClient = object : WebChromeClient() {
            override fun onConsoleMessage(cm: ConsoleMessage?): Boolean {
                if (cm != null && !disposed) {
                    val level = cm.messageLevel()?.name?.lowercase() ?: "log"
                    val msg = cm.message().orEmpty()
                    val payload = JSONObject(
                        mapOf(
                            "type" to "__console",
                            "level" to level,
                            "message" to msg,
                        ),
                    ).toString()
                    mainHandler.post {
                        if (!disposed) channel.invokeMethod("onMessage", payload)
                    }
                }
                return true
            }
        }

        webView.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(
                view: WebView?,
                request: WebResourceRequest?,
            ): WebResourceResponse? {
                val reqUrl = request?.url ?: return null
                val scheme = reqUrl.scheme?.lowercase()
                val host = reqUrl.host?.lowercase()
                if (scheme == "https" && host == "noklyr.local") {
                    val path = reqUrl.encodedPath ?: (reqUrl.path ?: "/")
                    if (path.startsWith("/__packages/js/") && jsPackagesFile != null) {
                        val rel = path.removePrefix("/__packages/js/")
                        return WorkspaceFsBridge.serveConfinedLocalFile(jsPackagesFile, rel)
                            ?: WorkspaceFsBridge.forbiddenResponse(404, "Missing JS package asset")
                    }
                    if (workspaceFile != null && allowedUiSubfolder != null) {
                        return WorkspaceFsBridge.serveConfinedSubfolder(
                            workspaceRoot = workspaceFile,
                            allowedSubfolderRel = allowedUiSubfolder,
                            rawRequestPath = path,
                        )
                    }
                    return WorkspaceFsBridge.forbiddenResponse(403, "Forbidden")
                }
                if (scheme in setOf("http", "https")) {
                    return WorkspaceFsBridge.forbiddenResponse(403, "External network blocked")
                }
                return null
            }

            override fun shouldOverrideUrlLoading(
                view: WebView?,
                request: WebResourceRequest?,
            ): Boolean = true
        }

        channel.setMethodCallHandler { call, result ->
            if (disposed) {
                result.error("DISPOSED", "WebView disposed", null)
                return@setMethodCallHandler
            }
            when (call.method) {
                "loadHtml" -> {
                    val baseUrl = call.argument<String>("baseUrl")
                        ?: (allowedUiSubfolder?.let { "https://noklyr.local$it/" } ?: "https://noklyr.local/")
                    val html = call.argument<String>("html") ?: ""
                    mainHandler.post {
                        if (!disposed) {
                            webView.loadDataWithBaseURL(baseUrl, html, "text/html", "UTF-8", null)
                        }
                        result.success(true)
                    }
                }

                "evalJs" -> {
                    val js = call.argument<String>("js") ?: ""
                    mainHandler.post {
                        if (!disposed) {
                            webView.evaluateJavascript(js, null)
                        }
                        result.success(true)
                    }
                }

                "setBackgroundColor" -> {
                    val color = call.argument<Number>("color")?.toInt() ?: 0xFF0A0A0A.toInt()
                    mainHandler.post {
                        if (!disposed) webView.setBackgroundColor(color)
                        result.success(true)
                    }
                }

                else -> result.notImplemented()
            }
        }

        val initialHtml = params["html"]?.toString()
        val initialBaseUrl = params["baseUrl"]?.toString()
            ?: (allowedUiSubfolder?.let { "https://noklyr.local$it/" } ?: "https://noklyr.local/")
        if (!initialHtml.isNullOrEmpty()) {
            webView.loadDataWithBaseURL(initialBaseUrl, initialHtml, "text/html", "UTF-8", null)
        }
    }

    override fun getView(): View = webView

    override fun dispose() {
        if (disposed) return
        disposed = true
        channel.setMethodCallHandler(null)
        mainHandler.post {
            try {
                webView.stopLoading()
                webView.loadUrl("about:blank")
                webView.removeJavascriptInterface("NoklyrExtNative")
                webView.onPause()
                webView.destroy()
            } catch (_: Exception) {
            }
        }
    }
}
