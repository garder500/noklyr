package com.noklyr.noklyr

import android.annotation.SuppressLint
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.webkit.ConsoleMessage
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayInputStream
import java.util.concurrent.atomic.AtomicBoolean
import org.json.JSONObject

/**
 * Native Android headless WebView bridge for:
 * 1. `scrapeUrl`: Renders JS-heavy / SPA web pages and extracts clean text/Markdown.
 * 2. `evalJs`: Executes dynamic async JavaScript snippets in a sandboxed V8/WebView context.
 * 3. `startCodeSession` / `cancelCodeSession`: Hardened bidirectional Code Mode sandbox.
 */
class WebViewBridge(
    private val context: Context,
    private val channel: MethodChannel? = null,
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
}
