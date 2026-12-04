package com.noklyr.noklyr

import android.annotation.SuppressLint
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.webkit.JavascriptInterface
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicBoolean
import org.json.JSONObject

/**
 * Native Android headless WebView bridge for:
 * 1. `scrapeUrl`: Renders JS-heavy / SPA web pages and extracts clean text/Markdown.
 * 2. `evalJs`: Executes dynamic async JavaScript snippets in a sandboxed V8/WebView context.
 */
class WebViewBridge(private val context: Context) {
    private val mainHandler = Handler(Looper.getMainLooper())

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
}
