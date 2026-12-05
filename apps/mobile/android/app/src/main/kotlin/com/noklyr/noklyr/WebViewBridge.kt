package com.noklyr.noklyr

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.util.Log
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.webkit.ConsoleMessage
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.util.concurrent.atomic.AtomicBoolean
import org.json.JSONObject

/**
 * Native Android headless WebView bridge for:
 * 1. `scrapeUrl`: Renders JS-heavy / SPA web pages and extracts clean text/Markdown.
 * 2. `evalJs`: Executes dynamic async JavaScript snippets in a sandboxed V8/WebView context.
 * 3. `startCodeSession` / `cancelCodeSession`: Hardened bidirectional Code Mode sandbox.
 * 4. `captureRender`: Offscreen WebView screenshot + console errors + DOM overflow telemetry.
 */
class WebViewBridge(
    private val context: Context,
    private val channel: MethodChannel? = null,
    private val activityProvider: (() -> Activity?)? = null,
) {
    private class CodeSession(
        val sessionId: String,
        val webView: WebView,
        val result: MethodChannel.Result,
        val done: AtomicBoolean = AtomicBoolean(false),
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private val codeSessions = mutableMapOf<String, CodeSession>()

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "scrapeUrl" -> {
                val url = call.argument<String>("url")
                val selector = call.argument<String>("selector") ?: ""
                val waitMs = (call.argument<Int>("waitMs") ?: 1200).coerceIn(0, 8000)
                if (url.isNullOrBlank()) {
                    result.error("INVALID_ARG", "url is required", null)
                    return
                }
                scrapeUrl(url, selector, waitMs.toLong(), result)
            }

            "evalJs" -> {
                val script = call.argument<String>("script")
                val argsJson = call.argument<String>("argsJson") ?: "{}"
                val timeoutMs = (call.argument<Int>("timeoutMs") ?: 15000).coerceIn(1000, 30000)
                if (script.isNullOrBlank()) {
                    result.error("INVALID_ARG", "script is required", null)
                    return
                }
                evalJs(script, argsJson, timeoutMs.toLong(), result)
            }

            "startCodeSession" -> {
                val sessionId = call.argument<String>("sessionId")
                val sdkPreludeJs = call.argument<String>("sdkPreludeJs") ?: ""
                val code = call.argument<String>("code")
                if (sessionId.isNullOrBlank() || code.isNullOrBlank()) {
                    result.error("INVALID_ARG", "sessionId and code are required", null)
                    return
                }
                startCodeSession(sessionId, sdkPreludeJs, code, result)
            }

            "cancelCodeSession" -> {
                val sessionId = call.argument<String>("sessionId") ?: ""
                cancelCodeSession(sessionId, result)
            }

            "captureRender" -> {
                val html = call.argument<String>("html")
                val cssWidth = (call.argument<Int>("cssWidth") ?: 390).coerceIn(240, 1024)
                val cssHeight = (call.argument<Int>("cssHeight") ?: 844).coerceIn(240, 1600)
                val waitMs = (call.argument<Int>("waitMs") ?: 700).coerceIn(100, 5000)
                val evalJs = call.argument<String>("evalJs")?.takeIf { it.isNotBlank() }
                val bgColor = call.argument<Number>("backgroundColor")?.toInt() ?: 0xFF0A0A0A.toInt()
                if (html.isNullOrBlank()) {
                    result.error("INVALID_ARG", "html is required", null)
                    return
                }
                captureRender(
                    html = html,
                    cssWidth = cssWidth,
                    cssHeight = cssHeight,
                    waitMs = waitMs.toLong(),
                    evalJs = evalJs,
                    backgroundColor = bgColor,
                    result = result,
                )
            }

            else -> result.notImplemented()
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun scrapeUrl(
        url: String,
        selector: String,
        waitMs: Long,
        result: MethodChannel.Result,
    ) {
        mainHandler.post {
            val done = AtomicBoolean(false)
            val webView = WebView(context)
            val settings = webView.settings
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.blockNetworkImage = true
            settings.cacheMode = WebSettings.LOAD_NO_CACHE
            settings.userAgentString =
                "Mozilla/5.0 (Linux; Android 15; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36"

            fun finishSuccess(payload: Map<String, Any?>) {
                if (!done.compareAndSet(false, true)) return
                mainHandler.post {
                    try {
                        webView.stopLoading()
                        webView.destroy()
                    } catch (_: Exception) {
                    }
                    result.success(payload)
                }
            }

            fun finishError(code: String, msg: String) {
                if (!done.compareAndSet(false, true)) return
                mainHandler.post {
                    try {
                        webView.stopLoading()
                        webView.destroy()
                    } catch (_: Exception) {
                    }
                    result.error(code, msg, null)
                }
            }

            val timeoutRunnable = Runnable {
                finishError("WEBVIEW_TIMEOUT", "Timed out rendering $url")
            }
            mainHandler.postDelayed(timeoutRunnable, 15000L)

            val escapedSelector = JSONObject.quote(selector)
            val extractJs = """
                (function() {
                  try {
                    const sel = $escapedSelector;
                    const root = sel ? (document.querySelector(sel) || document.body) : (document.querySelector('main, article') || document.body);
                    if (!root) return JSON.stringify({ title: document.title || '', text: '' });
                    const clone = root.cloneNode(true);
                    clone.querySelectorAll('script, style, noscript, svg, iframe, nav, footer').forEach(el => el.remove());
                    const text = (clone.innerText || clone.textContent || '')
                      .replace(/\n{3,}/g, '\n\n')
                      .trim();
                    return JSON.stringify({
                      title: document.title || '',
                      url: window.location.href || '',
                      text: text.slice(0, 16000)
                    });
                  } catch (e) {
                    return JSON.stringify({ error: String(e) });
                  }
                })();
            """.trimIndent()

            webView.webViewClient = object : WebViewClient() {
                private var extracted = false

                override fun onPageFinished(view: WebView?, loadedUrl: String?) {
                    if (extracted || done.get()) return
                    extracted = true
                    mainHandler.postDelayed({
                        if (done.get()) return@postDelayed
                        webView.evaluateJavascript(extractJs) { raw ->
                            mainHandler.removeCallbacks(timeoutRunnable)
                            try {
                                val unquoted = if (raw != null && raw.startsWith("\"") && raw.endsWith("\"")) {
                                    JSONObject("{\"v\":$raw}").getString("v")
                                } else {
                                    raw ?: "{}"
                                }
                                val obj = JSONObject(unquoted)
                                if (obj.has("error")) {
                                    finishError("SCRAPE_JS_ERROR", obj.getString("error"))
                                } else {
                                    finishSuccess(
                                        mapOf(
                                            "title" to obj.optString("title", ""),
                                            "url" to obj.optString("url", url),
                                            "text" to obj.optString("text", ""),
                                        ),
                                    )
                                }
                            } catch (e: Exception) {
                                finishError("SCRAPE_PARSE_ERROR", e.message ?: "Parse failed")
                            }
                        }
                    }, waitMs)
                }

                override fun onReceivedError(
                    view: WebView?,
                    request: WebResourceRequest?,
                    error: WebResourceError?,
                ) {
                    if (request?.isForMainFrame == true) {
                        mainHandler.removeCallbacks(timeoutRunnable)
                        finishError(
                            "WEBVIEW_ERROR",
                            error?.description?.toString() ?: "Failed to load $url",
                        )
                    }
                }
            }

            webView.loadUrl(url)
        }
    }

    @SuppressLint("SetJavaScriptEnabled", "AddJavascriptInterface")
    private fun evalJs(
        script: String,
        argsJson: String,
        timeoutMs: Long,
        result: MethodChannel.Result,
    ) {
        mainHandler.post {
            val done = AtomicBoolean(false)
            val webView = WebView(context)
            val settings = webView.settings
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = false
            settings.allowFileAccess = false
            settings.allowContentAccess = false

            fun cleanup() {
                mainHandler.post {
                    try {
                        webView.stopLoading()
                        webView.removeJavascriptInterface("NoklyrHost")
                        webView.destroy()
                    } catch (_: Exception) {
                    }
                }
            }

            val timeoutRunnable = Runnable {
                if (done.compareAndSet(false, true)) {
                    cleanup()
                    result.error("JS_TIMEOUT", "Script timed out after ${timeoutMs}ms", null)
                }
            }
            mainHandler.postDelayed(timeoutRunnable, timeoutMs)

            webView.addJavascriptInterface(
                object {
                    @JavascriptInterface
                    fun resolve(payloadJson: String) {
                        if (!done.compareAndSet(false, true)) return
                        mainHandler.removeCallbacks(timeoutRunnable)
                        cleanup()
                        mainHandler.post {
                            result.success(payloadJson)
                        }
                    }
                },
                "NoklyrHost",
            )

            val safeArgs = JSONObject.quote(argsJson)
            val safeScript = JSONObject.quote(script)
            val html = """
                <!doctype html>
                <html><body><script>
                (async () => {
                  const logs = [];
                  const fmt = (v) => typeof v === 'string' ? v : (() => { try { return JSON.stringify(v); } catch { return String(v); } })();
                  console.log = (...a) => logs.push(a.map(fmt).join(' '));
                  console.warn = (...a) => logs.push('[warn] ' + a.map(fmt).join(' '));
                  console.error = (...a) => logs.push('[error] ' + a.map(fmt).join(' '));
                  try {
                    const args = JSON.parse($safeArgs);
                    const fn = new Function('args', 'return (async () => {\n' + $safeScript + '\n})();');
                    const out = await fn(args);
                    NoklyrHost.resolve(JSON.stringify({ ok: true, result: out === undefined ? null : out, logs }));
                  } catch (err) {
                    NoklyrHost.resolve(JSON.stringify({ ok: false, error: err && err.stack ? String(err.stack) : String(err), logs }));
                  }
                })();
                </script></body></html>
            """.trimIndent()

            webView.loadDataWithBaseURL("https://noklyr.local/", html, "text/html", "UTF-8", null)
        }
    }

    @SuppressLint("SetJavaScriptEnabled", "AddJavascriptInterface")
    private fun startCodeSession(
        sessionId: String,
        sdkPreludeJs: String,
        code: String,
        result: MethodChannel.Result,
    ) {
        mainHandler.post {
            val webView = WebView(context)
            val settings = webView.settings
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = false
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            settings.cacheMode = WebSettings.LOAD_NO_CACHE
            settings.javaScriptCanOpenWindowsAutomatically = false
            settings.setSupportMultipleWindows(false)
            webView.onResume()
            webView.resumeTimers()

            val session = CodeSession(
                sessionId = sessionId,
                webView = webView,
                result = result,
            )
            codeSessions[sessionId] = session

            fun destroySessionWebView() {
                try {
                    webView.stopLoading()
                    webView.removeJavascriptInterface("NoklyrCodeHost")
                    webView.destroy()
                } catch (_: Exception) {
                }
            }

            fun finishSession(payloadJson: String) {
                if (!session.done.compareAndSet(false, true)) return
                mainHandler.post {
                    codeSessions.remove(sessionId)
                    destroySessionWebView()
                    result.success(payloadJson)
                }
            }

            // Block every subresource, external URL, and navigation away from the local sandbox origin.
            webView.webViewClient = object : WebViewClient() {
                override fun shouldInterceptRequest(
                    view: WebView?,
                    request: WebResourceRequest?,
                ): WebResourceResponse? {
                    val url = request?.url
                    val scheme = url?.scheme?.lowercase()
                    val host = url?.host?.lowercase()
                    if (
                        request?.isForMainFrame == true &&
                        (scheme == "data" || scheme == "about" || host == "noklyr.local")
                    ) {
                        return null
                    }
                    Log.w(
                        "NoklyrCodeMode",
                        "Blocked WebView request mainFrame=${request?.isForMainFrame} url=${url?.toString()?.take(120)}",
                    )
                    return WebResourceResponse(
                        "text/plain",
                        "utf-8",
                        403,
                        "Forbidden",
                        emptyMap(),
                        ByteArrayInputStream(ByteArray(0)),
                    )
                }

                override fun shouldOverrideUrlLoading(
                    view: WebView?,
                    request: WebResourceRequest?,
                ): Boolean = true
            }

            webView.webChromeClient = object : WebChromeClient() {
                override fun onConsoleMessage(cm: ConsoleMessage?): Boolean {
                    if (cm != null) {
                        val level = cm.messageLevel()
                        val msg = "JS[${level?.name}] ${cm.message()} (${cm.sourceId()}:${cm.lineNumber()})"
                        if (level == ConsoleMessage.MessageLevel.ERROR) {
                            Log.e("NoklyrCodeMode", msg)
                        } else if (level == ConsoleMessage.MessageLevel.WARNING) {
                            Log.w("NoklyrCodeMode", msg)
                        }
                    }
                    return true
                }
            }

            webView.addJavascriptInterface(
                object {
                    @JavascriptInterface
                    fun callTool(reqId: String, toolName: String, argsJson: String) {
                        mainHandler.post {
                            val active = codeSessions[sessionId]
                            if (active == null || active.done.get()) return@post
                            val ch = channel
                            if (ch == null) {
                                val js = "window.__noklyrDeliver(${JSONObject.quote(reqId)}, false, ${JSONObject.quote("MethodChannel unavailable")});"
                                active.webView.evaluateJavascript(js, null)
                                return@post
                            }
                            ch.invokeMethod(
                                "codeModeToolCall",
                                mapOf(
                                    "sessionId" to sessionId,
                                    "reqId" to reqId,
                                    "toolName" to toolName,
                                    "argsJson" to argsJson,
                                ),
                                object : MethodChannel.Result {
                                    override fun success(res: Any?) {
                                        if (active.done.get()) return
                                        val map = res as? Map<*, *>
                                        val ok = map?.get("ok") == true
                                        val payload = if (ok) {
                                            map["result"]?.toString() ?: ""
                                        } else {
                                            map?.get("error")?.toString() ?: "Tool call failed"
                                        }
                                        val js = "window.__noklyrDeliver(${JSONObject.quote(reqId)}, $ok, ${JSONObject.quote(payload)});"
                                        active.webView.evaluateJavascript(js, null)
                                    }

                                    override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
                                        if (active.done.get()) return
                                        val msg = errorMessage ?: errorCode
                                        val js = "window.__noklyrDeliver(${JSONObject.quote(reqId)}, false, ${JSONObject.quote(msg)});"
                                        active.webView.evaluateJavascript(js, null)
                                    }

                                    override fun notImplemented() {
                                        if (active.done.get()) return
                                        val js = "window.__noklyrDeliver(${JSONObject.quote(reqId)}, false, ${JSONObject.quote("codeModeToolCall not implemented")});"
                                        active.webView.evaluateJavascript(js, null)
                                    }
                                },
                            )
                        }
                    }

                    @JavascriptInterface
                    fun finish(payloadJson: String) {
                        finishSession(payloadJson)
                    }
                },
                "NoklyrCodeHost",
            )

            val safePrelude = JSONObject.quote(sdkPreludeJs).replace("</", "<\\/")
            val safeCode = JSONObject.quote(code).replace("</", "<\\/")
            val html = """
                <!doctype html>
                <html><body><script>
                (async () => {
                  const logs = [];
                  const fmt = (v) => typeof v === 'string' ? v : (() => { try { return JSON.stringify(v); } catch { return String(v); } })();
                  console.log = (...a) => logs.push(a.map(fmt).join(' '));
                  console.warn = (...a) => logs.push('[warn] ' + a.map(fmt).join(' '));
                  console.error = (...a) => logs.push('[error] ' + a.map(fmt).join(' '));

                  const __netErr = () => {
                    throw new Error('Direct network access is disabled in Code Mode. Use noklyr.* or mcp.* tools.');
                  };
                  globalThis.fetch = async () => __netErr();
                  globalThis.XMLHttpRequest = function() { __netErr(); };
                  globalThis.WebSocket = function() { __netErr(); };
                  globalThis.EventSource = function() { __netErr(); };
                  if (globalThis.navigator) {
                    try {
                      Object.defineProperty(globalThis.navigator, 'sendBeacon', { value: () => false, configurable: true });
                    } catch (_) {}
                  }

                  const __pending = new Map();
                  let __seq = 0;
                  window.__noklyrDeliver = (reqId, ok, payload) => {
                    const entry = __pending.get(reqId);
                    if (!entry) return;
                    __pending.delete(reqId);
                    if (ok) entry.resolve(payload);
                    else entry.reject(new Error(String(payload)));
                  };
                  globalThis.__noklyrCall = (toolName, args) => new Promise((resolve, reject) => {
                    const reqId = 'r_' + (++__seq);
                    __pending.set(reqId, { resolve, reject });
                    try {
                      NoklyrCodeHost.callTool(reqId, String(toolName), JSON.stringify(args || {}));
                    } catch (err) {
                      __pending.delete(reqId);
                      reject(err);
                    }
                  });

                  const finishErr = (err) => {
                    NoklyrCodeHost.finish(JSON.stringify({
                      ok: false,
                      error: err && err.stack ? String(err.stack) : String(err || 'Unknown sandbox error'),
                      logs,
                    }));
                  };
                  window.addEventListener('error', (ev) => {
                    finishErr((ev && (ev.error || ev.message)) || 'Uncaught script error');
                  });
                  window.addEventListener('unhandledrejection', (ev) => {
                    finishErr((ev && ev.reason) || 'Unhandled promise rejection');
                  });

                  try {
                    const initSdk = new Function($safePrelude);
                    initSdk();
                    const fn = new Function('return (async () => {\n' + $safeCode + '\n})();');
                    const out = await fn();
                    NoklyrCodeHost.finish(JSON.stringify({
                      ok: true,
                      result: out === undefined ? null : out,
                      logs,
                    }));
                  } catch (err) {
                    finishErr(err);
                  }
                })();
                </script></body></html>
            """.trimIndent()

            webView.loadDataWithBaseURL("https://noklyr.local/", html, "text/html", "UTF-8", null)
        }
    }

    private fun cancelCodeSession(
        sessionId: String,
        result: MethodChannel.Result,
    ) {
        mainHandler.post {
            val session = codeSessions.remove(sessionId)
            if (session != null) {
                try {
                    session.webView.stopLoading()
                    session.webView.removeJavascriptInterface("NoklyrCodeHost")
                    session.webView.destroy()
                } catch (_: Exception) {
                }
                if (session.done.compareAndSet(false, true)) {
                    session.result.success(
                        JSONObject(
                            mapOf(
                                "ok" to false,
                                "error" to "Cancelled by the user.",
                                "logs" to emptyList<String>(),
                            ),
                        ).toString(),
                    )
                }
                result.success(true)
            } else {
                result.success(false)
            }
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun captureRender(
        html: String,
        cssWidth: Int,
        cssHeight: Int,
        waitMs: Long,
        evalJs: String?,
        backgroundColor: Int,
        result: MethodChannel.Result,
    ) {
        mainHandler.post {
            try {
                WebView.enableSlowWholeDocumentDraw()
            } catch (_: Throwable) {
            }

            val activity = activityProvider?.invoke()
            val hostCtx: Context = activity ?: context
            val density = hostCtx.resources.displayMetrics.density.coerceIn(1f, 3.5f)
            val viewWidthPx = (cssWidth * density).toInt().coerceIn(240, 1440)
            val viewHeightPx = (cssHeight * density).toInt().coerceIn(240, 2800)

            val done = AtomicBoolean(false)
            val consoleErrors = mutableListOf<String>()
            val consoleWarnings = mutableListOf<String>()
            var evalResultText: String? = null
            var container: FrameLayout? = null
            val contentRoot = activity?.findViewById<ViewGroup>(android.R.id.content)

            val webView = WebView(hostCtx)
            webView.alpha = 1.0f
            webView.setBackgroundColor(backgroundColor)
            webView.setLayerType(View.LAYER_TYPE_SOFTWARE, null)
            webView.isVerticalScrollBarEnabled = false
            webView.isHorizontalScrollBarEnabled = false

            val settings = webView.settings
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            settings.useWideViewPort = true
            settings.loadWithOverviewMode = true
            settings.cacheMode = WebSettings.LOAD_NO_CACHE

            if (contentRoot != null) {
                val frame = object : FrameLayout(hostCtx) {
                    override fun onInterceptTouchEvent(ev: MotionEvent?): Boolean = false
                    override fun dispatchTouchEvent(ev: MotionEvent?): Boolean = false
                }
                frame.alpha = 0.001f
                frame.isClickable = false
                frame.isFocusable = false
                frame.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
                frame.addView(webView, FrameLayout.LayoutParams(viewWidthPx, viewHeightPx))
                contentRoot.addView(frame, ViewGroup.LayoutParams(viewWidthPx, viewHeightPx))
                container = frame
            }

            val widthSpec = View.MeasureSpec.makeMeasureSpec(viewWidthPx, View.MeasureSpec.EXACTLY)
            val heightSpec = View.MeasureSpec.makeMeasureSpec(viewHeightPx, View.MeasureSpec.EXACTLY)
            webView.measure(widthSpec, heightSpec)
            webView.layout(0, 0, viewWidthPx, viewHeightPx)

            fun cleanup() {
                mainHandler.post {
                    try {
                        container?.let { frame ->
                            frame.removeView(webView)
                            (frame.parent as? ViewGroup)?.removeView(frame)
                        }
                        webView.stopLoading()
                        webView.destroy()
                    } catch (_: Exception) {
                    }
                }
            }

            val timeoutRunnable = Runnable {
                if (done.compareAndSet(false, true)) {
                    cleanup()
                    result.error("PREVIEW_TIMEOUT", "WebView captureRender timed out", null)
                }
            }
            mainHandler.postDelayed(timeoutRunnable, 12000L)

            fun finishWithBitmap(domMetricsJson: String) {
                if (!done.compareAndSet(false, true)) return
                mainHandler.removeCallbacks(timeoutRunnable)
                try {
                    val maxEdge = 960
                    val scale = minOf(
                        1.0f,
                        maxEdge.toFloat() / maxOf(viewWidthPx, viewHeightPx).toFloat(),
                    )
                    val outW = (viewWidthPx * scale).toInt().coerceAtLeast(1)
                    val outH = (viewHeightPx * scale).toInt().coerceAtLeast(1)

                    val bmp = Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888)
                    val canvas = Canvas(bmp)
                    canvas.drawColor(backgroundColor)
                    canvas.save()
                    canvas.scale(scale, scale)
                    webView.measure(widthSpec, heightSpec)
                    webView.layout(0, 0, viewWidthPx, viewHeightPx)
                    webView.draw(canvas)
                    canvas.restore()

                    val nonBlankPercent = computeNonBlankPercent(bmp, backgroundColor)
                    val baos = ByteArrayOutputStream()
                    bmp.compress(Bitmap.CompressFormat.PNG, 90, baos)
                    bmp.recycle()
                    val pngBase64 = Base64.encodeToString(baos.toByteArray(), Base64.NO_WRAP)

                    cleanup()
                    result.success(
                        mapOf(
                            "pngBase64" to pngBase64,
                            "width" to outW,
                            "height" to outH,
                            "cssWidth" to cssWidth,
                            "cssHeight" to cssHeight,
                            "nonBlankPercent" to nonBlankPercent,
                            "consoleErrors" to consoleErrors.toList(),
                            "consoleWarnings" to consoleWarnings.toList(),
                            "domMetricsJson" to domMetricsJson,
                            "evalResult" to evalResultText,
                        ),
                    )
                } catch (e: Exception) {
                    cleanup()
                    result.error("PREVIEW_CAPTURE_ERROR", e.message ?: "Bitmap capture failed", null)
                }
            }

            fun snapshotAfterSync(domMetricsJson: String) {
                webView.invalidate()
                val synced = AtomicBoolean(false)
                fun triggerDraw() {
                    if (!synced.compareAndSet(false, true) || done.get()) return
                    mainHandler.postDelayed({ finishWithBitmap(domMetricsJson) }, 80L)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    try {
                        webView.postVisualStateCallback(
                            1L,
                            object : WebView.VisualStateCallback() {
                                override fun onComplete(requestId: Long) {
                                    triggerDraw()
                                }
                            },
                        )
                        mainHandler.postDelayed({ triggerDraw() }, 300L)
                    } catch (_: Throwable) {
                        triggerDraw()
                    }
                } else {
                    triggerDraw()
                }
            }

            val domProbeJs = """
                (function() {
                  try {
                    const docEl = document.documentElement;
                    const body = document.body;
                    const sw = Math.max(docEl ? docEl.scrollWidth : 0, body ? body.scrollWidth : 0);
                    const cw = docEl ? docEl.clientWidth : window.innerWidth;
                    const sh = Math.max(docEl ? docEl.scrollHeight : 0, body ? body.scrollHeight : 0);
                    const ch = docEl ? docEl.clientHeight : window.innerHeight;
                    const imgs = Array.from(document.querySelectorAll('img'));
                    const broken = imgs.filter(img => !img.complete || img.naturalWidth === 0).length;
                    const text = body ? (body.innerText || body.textContent || '').replace(/\s+/g, ' ').trim().slice(0, 600) : '';
                    return JSON.stringify({
                      scrollWidth: sw,
                      clientWidth: cw,
                      scrollHeight: sh,
                      clientHeight: ch,
                      horizontalOverflowPx: Math.max(0, sw - cw),
                      canvasCount: document.querySelectorAll('canvas').length,
                      svgCount: document.querySelectorAll('svg').length,
                      imgCount: imgs.length,
                      brokenImages: broken,
                      visibleTextExcerpt: text,
                      bootErrors: Array.isArray(window.__noklyrPreviewErrors) ? window.__noklyrPreviewErrors : []
                    });
                  } catch (e) {
                    return JSON.stringify({ error: String(e) });
                  }
                })();
            """.trimIndent()

            fun probeDomAndCapture() {
                if (done.get()) return
                webView.evaluateJavascript(domProbeJs) { raw ->
                    val domJson = if (raw != null && raw.startsWith("\"") && raw.endsWith("\"")) {
                        try {
                            JSONObject("{\"v\":$raw}").getString("v")
                        } catch (_: Exception) {
                            "{}"
                        }
                    } else {
                        raw ?: "{}"
                    }
                    snapshotAfterSync(domJson)
                }
            }

            webView.webChromeClient = object : WebChromeClient() {
                override fun onConsoleMessage(consoleMessage: ConsoleMessage?): Boolean {
                    val msg = consoleMessage?.message()?.trim().orEmpty()
                    if (msg.isNotEmpty()) {
                        when (consoleMessage?.messageLevel()) {
                            ConsoleMessage.MessageLevel.ERROR ->
                                if (consoleErrors.size < 30) consoleErrors.add(msg)
                            ConsoleMessage.MessageLevel.WARNING ->
                                if (consoleWarnings.size < 20) consoleWarnings.add(msg)
                            else -> {}
                        }
                    }
                    return true
                }
            }

            webView.webViewClient = object : WebViewClient() {
                private var settled = false

                override fun shouldInterceptRequest(
                    view: WebView?,
                    request: WebResourceRequest?,
                ): WebResourceResponse? {
                    val reqUrl = request?.url?.toString() ?: return null
                    if ((reqUrl.startsWith("http://") || reqUrl.startsWith("https://")) &&
                        !reqUrl.startsWith("https://noklyr.local/")
                    ) {
                        return WebResourceResponse(
                            "text/plain",
                            "utf-8",
                            204,
                            "No Content",
                            emptyMap(),
                            ByteArrayInputStream(ByteArray(0)),
                        )
                    }
                    return null
                }

                override fun onPageFinished(view: WebView?, loadedUrl: String?) {
                    if (settled || done.get()) return
                    settled = true
                    mainHandler.postDelayed({
                        if (done.get()) return@postDelayed
                        if (evalJs != null) {
                            val safeScript = JSONObject.quote(evalJs)
                            val evalWrapper = """
                                (function() {
                                  try {
                                    const res = eval($safeScript);
                                    return res === undefined ? 'ok' : (typeof res === 'string' ? res : JSON.stringify(res));
                                  } catch (e) {
                                    return 'EVAL_ERROR: ' + (e && e.message ? e.message : String(e));
                                  }
                                })();
                            """.trimIndent()
                            webView.evaluateJavascript(evalWrapper) { rawEval ->
                                evalResultText = if (rawEval != null && rawEval.startsWith("\"") && rawEval.endsWith("\"")) {
                                    try {
                                        JSONObject("{\"v\":$rawEval}").getString("v")
                                    } catch (_: Exception) {
                                        rawEval
                                    }
                                } else {
                                    rawEval
                                }
                                mainHandler.postDelayed({ probeDomAndCapture() }, 250L)
                            }
                        } else {
                            probeDomAndCapture()
                        }
                    }, waitMs)
                }

                override fun onReceivedError(
                    view: WebView?,
                    request: WebResourceRequest?,
                    error: WebResourceError?,
                ) {
                    if (request?.isForMainFrame == true && consoleErrors.size < 30) {
                        consoleErrors.add(error?.description?.toString() ?: "Main frame load error")
                    }
                }
            }

            webView.loadDataWithBaseURL("https://noklyr.local/", html, "text/html", "UTF-8", null)
        }
    }

    private fun computeNonBlankPercent(bmp: Bitmap, bgColor: Int): Int {
        val bgR = Color.red(bgColor)
        val bgG = Color.green(bgColor)
        val bgB = Color.blue(bgColor)
        val cols = 24
        val rows = 24
        var total = 0
        var nonBlank = 0
        for (yStep in 0 until rows) {
            val y = ((yStep + 0.5f) * bmp.height / rows).toInt().coerceIn(0, bmp.height - 1)
            for (xStep in 0 until cols) {
                val x = ((xStep + 0.5f) * bmp.width / cols).toInt().coerceIn(0, bmp.width - 1)
                val px = bmp.getPixel(x, y)
                val diff = kotlin.math.abs(Color.red(px) - bgR) +
                    kotlin.math.abs(Color.green(px) - bgG) +
                    kotlin.math.abs(Color.blue(px) - bgB)
                total++
                if (diff > 24) nonBlank++
            }
        }
        return if (total == 0) 0 else ((nonBlank * 100.0) / total).toInt().coerceIn(0, 100)
    }
}
