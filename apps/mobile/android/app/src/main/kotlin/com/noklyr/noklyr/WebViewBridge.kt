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
import androidx.javascriptengine.JavaScriptSandbox
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.UUID
import java.util.concurrent.CancellationException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Future
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference
import org.json.JSONArray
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
    private val activeSandboxSessions = ConcurrentHashMap<String, () -> Unit>()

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

            "sandboxCapabilities" -> {
                result.success(
                    mapOf(
                        "jsIsolateSupported" to isJsSandboxSupported(),
                        "webViewAvailable" to true,
                    ),
                )
            }

            "evalJs" -> {
                val script = call.argument<String>("script")
                val argsJson = call.argument<String>("argsJson") ?: "{}"
                val timeoutMs = (call.argument<Int>("timeoutMs") ?: 15000).coerceIn(1000, 60000)
                val workspaceDir = call.argument<String>("workspaceDir")?.takeIf { it.isNotBlank() }
                val jsPackagesDir = call.argument<String>("jsPackagesDir")?.takeIf { it.isNotBlank() }
                val cwd = call.argument<String>("cwd")?.takeIf { it.isNotBlank() } ?: "/"
                val useFastIsolate = call.argument<Boolean>("useFastIsolate") ?: true
                val readOnly = call.argument<Boolean>("readOnly") ?: false
                val sessionId = call.argument<String>("sessionId")?.takeIf { it.isNotBlank() }
                    ?: UUID.randomUUID().toString()
                if (script.isNullOrBlank()) {
                    result.error("INVALID_ARG", "script is required", null)
                    return
                }
                evalJs(
                    sessionId = sessionId,
                    script = script,
                    argsJson = argsJson,
                    timeoutMs = timeoutMs.toLong(),
                    workspaceDir = workspaceDir,
                    jsPackagesDir = jsPackagesDir,
                    cwd = cwd,
                    useFastIsolate = useFastIsolate,
                    readOnly = readOnly,
                    result = result,
                )
            }

            "runPython" -> {
                val script = call.argument<String>("script")
                val argsJson = call.argument<String>("argsJson") ?: "{}"
                val pyodideDir = call.argument<String>("pyodideDir")
                val workspaceDir = call.argument<String>("workspaceDir")?.takeIf { it.isNotBlank() }
                val cwd = call.argument<String>("cwd")?.takeIf { it.isNotBlank() } ?: "/"
                val timeoutMs = (call.argument<Int>("timeoutMs") ?: 30000).coerceIn(2000, 60000)
                val readOnly = call.argument<Boolean>("readOnly") ?: false
                val sessionId = call.argument<String>("sessionId")?.takeIf { it.isNotBlank() }
                    ?: UUID.randomUUID().toString()
                if (script.isNullOrBlank() || pyodideDir.isNullOrBlank()) {
                    result.error("INVALID_ARG", "script and pyodideDir are required", null)
                    return
                }
                runPython(
                    sessionId = sessionId,
                    script = script,
                    argsJson = argsJson,
                    pyodideDir = pyodideDir,
                    workspaceDir = workspaceDir,
                    cwd = cwd,
                    timeoutMs = timeoutMs.toLong(),
                    readOnly = readOnly,
                    result = result,
                )
            }

            "cancelSandboxSession" -> {
                val sessionId = call.argument<String>("sessionId") ?: ""
                val cancelFn = activeSandboxSessions.remove(sessionId)
                if (cancelFn != null) {
                    cancelFn()
                    result.success(true)
                } else {
                    result.success(false)
                }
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
                val workspaceDir = call.argument<String>("workspaceDir")?.takeIf { it.isNotBlank() }
                val jsPackagesDir = call.argument<String>("jsPackagesDir")?.takeIf { it.isNotBlank() }
                val allowedSubfolder = call.argument<String>("allowedSubfolder")?.takeIf { it.isNotBlank() }
                val basePath = call.argument<String>("basePath")?.takeIf { it.isNotBlank() } ?: "/"
                val bgColor = call.argument<Number>("backgroundColor")?.toInt() ?: 0xFF0A0A0A.toInt()
                val sessionId = call.argument<String>("sessionId")?.takeIf { it.isNotBlank() }
                    ?: UUID.randomUUID().toString()
                if (html.isNullOrBlank()) {
                    result.error("INVALID_ARG", "html is required", null)
                    return
                }
                captureRender(
                    sessionId = sessionId,
                    html = html,
                    cssWidth = cssWidth,
                    cssHeight = cssHeight,
                    waitMs = waitMs.toLong(),
                    evalJs = evalJs,
                    workspaceDir = workspaceDir,
                    jsPackagesDir = jsPackagesDir,
                    allowedSubfolder = allowedSubfolder,
                    basePath = basePath,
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

    private fun isJsSandboxSupported(): Boolean {
        return try {
            JavaScriptSandbox.isSupported()
        } catch (_: Throwable) {
            false
        }
    }

    @SuppressLint("SetJavaScriptEnabled", "AddJavascriptInterface")
    private fun evalJs(
        sessionId: String,
        script: String,
        argsJson: String,
        timeoutMs: Long,
        workspaceDir: String?,
        jsPackagesDir: String?,
        cwd: String,
        useFastIsolate: Boolean,
        readOnly: Boolean,
        result: MethodChannel.Result,
    ) {
        if (workspaceDir == null &&
            useFastIsolate &&
            !script.contains("await") &&
            !script.contains("noklyrImport") &&
            isJsSandboxSupported()
        ) {
            Thread {
                val cancelled = AtomicBoolean(false)
                val completed = AtomicBoolean(false)
                val connectFutureRef = AtomicReference<Future<*>?>(null)
                val evalFutureRef = AtomicReference<Future<*>?>(null)
                val sandboxRef = AtomicReference<JavaScriptSandbox?>(null)
                val isolateRef = AtomicReference<androidx.javascriptengine.JavaScriptIsolate?>(null)

                fun closeEngineResources() {
                    try {
                        evalFutureRef.getAndSet(null)?.cancel(true)
                    } catch (_: Throwable) {
                    }
                    try {
                        connectFutureRef.getAndSet(null)?.cancel(true)
                    } catch (_: Throwable) {
                    }
                    try {
                        isolateRef.getAndSet(null)?.close()
                    } catch (_: Throwable) {
                    }
                    try {
                        sandboxRef.getAndSet(null)?.close()
                    } catch (_: Throwable) {
                    }
                }

                activeSandboxSessions[sessionId] = {
                    cancelled.set(true)
                    closeEngineResources()
                    if (completed.compareAndSet(false, true)) {
                        val payload = JSONObject(
                            mapOf(
                                "ok" to false,
                                "engine" to "js_isolate",
                                "cancelled" to true,
                                "error" to "Cancelled by the user.",
                                "logs" to emptyList<String>(),
                            ),
                        ).toString()
                        mainHandler.post { result.success(payload) }
                    }
                }

                try {
                    val connectFuture = JavaScriptSandbox.createConnectedInstanceAsync(context)
                    connectFutureRef.set(connectFuture)
                    val sandbox = connectFuture.get(3000L, TimeUnit.MILLISECONDS)
                    sandboxRef.set(sandbox)
                    if (cancelled.get()) {
                        closeEngineResources()
                        return@Thread
                    }
                    val isolate = sandbox.createIsolate()
                    isolateRef.set(isolate)
                    if (cancelled.get()) {
                        closeEngineResources()
                        return@Thread
                    }

                    val safeArgs = JSONObject.quote(argsJson)
                    val safeScript = JSONObject.quote(script)
                    val code = """
                        (() => {
                          const logs = [];
                          const assertions = [];
                          const fmt = (v) => typeof v === 'string' ? v : (() => { try { return JSON.stringify(v); } catch { return String(v); } })();
                          const console = {
                            log: (...a) => logs.push(a.map(fmt).join(' ')),
                            warn: (...a) => logs.push('[warn] ' + a.map(fmt).join(' ')),
                            error: (...a) => logs.push('[error] ' + a.map(fmt).join(' ')),
                          };
                          globalThis.console = console;
                          globalThis.assert = (cond, msg) => {
                            const passed = !!cond;
                            assertions.push({ ok: passed, message: String(msg || (passed ? 'ok' : 'assertion failed')) });
                            if (!passed) throw new Error('AssertionError: ' + (msg || 'assertion failed'));
                          };
                          try {
                            const args = JSON.parse($safeArgs);
                            const fn = new Function('args', 'return (() => {\n' + $safeScript + '\n})();');
                            const out = fn(args);
                            return JSON.stringify({ ok: true, engine: 'js_isolate', result: out === undefined ? null : out, logs, assertions });
                          } catch (err) {
                            return JSON.stringify({ ok: false, engine: 'js_isolate', error: err && err.stack ? String(err.stack) : String(err), logs, assertions });
                          }
                        })();
                    """.trimIndent()
                    val evalFuture = isolate.evaluateJavaScriptAsync(code)
                    evalFutureRef.set(evalFuture)
                    val raw = evalFuture.get(timeoutMs, TimeUnit.MILLISECONDS)
                    activeSandboxSessions.remove(sessionId)
                    closeEngineResources()
                    if (completed.compareAndSet(false, true)) {
                        mainHandler.post { result.success(raw) }
                    }
                    return@Thread
                } catch (_: TimeoutException) {
                    activeSandboxSessions.remove(sessionId)
                    closeEngineResources()
                    if (completed.compareAndSet(false, true)) {
                        mainHandler.post {
                            result.error("JS_TIMEOUT", "Script timed out after ${timeoutMs}ms", null)
                        }
                    }
                    return@Thread
                } catch (_: CancellationException) {
                    activeSandboxSessions.remove(sessionId)
                    closeEngineResources()
                    if (completed.compareAndSet(false, true)) {
                        val payload = JSONObject(
                            mapOf(
                                "ok" to false,
                                "engine" to "js_isolate",
                                "cancelled" to true,
                                "error" to "Cancelled by the user.",
                                "logs" to emptyList<String>(),
                            ),
                        ).toString()
                        mainHandler.post { result.success(payload) }
                    }
                    return@Thread
                } catch (_: Throwable) {
                    activeSandboxSessions.remove(sessionId)
                    closeEngineResources()
                    if (cancelled.get() || completed.get()) {
                        return@Thread
                    }
                    // Fall back cleanly to WebView V8 below when fast isolate fails to spin up.
                }
                evalJsInWebView(sessionId, script, argsJson, timeoutMs, workspaceDir, jsPackagesDir, cwd, readOnly, result)
            }.start()
            return
        }

        evalJsInWebView(sessionId, script, argsJson, timeoutMs, workspaceDir, jsPackagesDir, cwd, readOnly, result)
    }

    @SuppressLint("SetJavaScriptEnabled", "AddJavascriptInterface")
    private fun evalJsInWebView(
        sessionId: String,
        script: String,
        argsJson: String,
        timeoutMs: Long,
        workspaceDir: String?,
        jsPackagesDir: String?,
        cwd: String,
        readOnly: Boolean,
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
            settings.cacheMode = WebSettings.LOAD_NO_CACHE

            val workspaceFile = workspaceDir?.let { File(it) }?.takeIf { it.exists() }
            if (workspaceFile != null) {
                webView.addJavascriptInterface(
                    WorkspaceFsBridge(workspaceFile, cwdRel = cwd, readOnly = readOnly),
                    "NoklyrFs",
                )
            }
            val jsPackagesFile = jsPackagesDir?.let { File(it) }?.takeIf { it.exists() }
            val jsIndexRaw = try {
                val idx = jsPackagesFile?.let { File(it, ".index.json") }
                if (idx != null && idx.isFile) {
                    JSONObject(idx.readText(Charsets.UTF_8)).toString()
                } else {
                    "{}"
                }
            } catch (_: Exception) {
                "{}"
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
                        return WorkspaceFsBridge.forbiddenResponse(403, "Forbidden")
                    }
                    if (scheme in setOf("http", "https")) {
                        return WorkspaceFsBridge.forbiddenResponse()
                    }
                    return null
                }

                override fun shouldOverrideUrlLoading(
                    view: WebView?,
                    request: WebResourceRequest?,
                ): Boolean = true
            }

            lateinit var timeoutRunnable: Runnable

            fun cleanup() {
                mainHandler.post {
                    activeSandboxSessions.remove(sessionId)
                    mainHandler.removeCallbacks(timeoutRunnable)
                    try {
                        webView.stopLoading()
                        webView.loadUrl("about:blank")
                        webView.removeJavascriptInterface("NoklyrHost")
                        webView.removeJavascriptInterface("NoklyrFs")
                        webView.onPause()
                        webView.destroy()
                    } catch (_: Exception) {
                    }
                }
            }

            timeoutRunnable = Runnable {
                if (done.compareAndSet(false, true)) {
                    cleanup()
                    result.error("JS_TIMEOUT", "Script timed out after ${timeoutMs}ms", null)
                }
            }
            mainHandler.postDelayed(timeoutRunnable, timeoutMs)

            activeSandboxSessions[sessionId] = {
                mainHandler.post {
                    if (done.compareAndSet(false, true)) {
                        cleanup()
                        result.success(
                            JSONObject(
                                mapOf(
                                    "ok" to false,
                                    "engine" to "webview_v8",
                                    "cancelled" to true,
                                    "error" to "Cancelled by the user.",
                                    "logs" to emptyList<String>(),
                                ),
                            ).toString(),
                        )
                    }
                }
            }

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

            val safeArgs = JSONObject.quote(argsJson).replace("</", "<\\/")
            val safeScript = JSONObject.quote(script).replace("</", "<\\/")
            val safePkgIndex = JSONObject.quote(jsIndexRaw).replace("</", "<\\/")
            val hasFs = workspaceFile != null
            val html = """
                <!doctype html>
                <html><body><script>
                (async () => {
                  const logs = [];
                  const assertions = [];
                  const fmt = (v) => typeof v === 'string' ? v : (() => { try { return JSON.stringify(v); } catch { return String(v); } })();
                  console.log = (...a) => logs.push(a.map(fmt).join(' '));
                  console.warn = (...a) => logs.push('[warn] ' + a.map(fmt).join(' '));
                  console.error = (...a) => logs.push('[error] ' + a.map(fmt).join(' '));
                  globalThis.assert = (cond, msg) => {
                    const passed = !!cond;
                    assertions.push({ ok: passed, message: String(msg || (passed ? 'ok' : 'assertion failed')) });
                    if (!passed) throw new Error('AssertionError: ' + (msg || 'assertion failed'));
                  };
                  const __pkgIndex = JSON.parse($safePkgIndex);
                  globalThis.noklyrImport = async (pkg) => {
                    const key = String(pkg || '').trim();
                    if (!key) throw new Error('Package name is required for noklyrImport()');
                    const lower = key.toLowerCase();
                    const slug = lower.replace(/@/g, '').replace(/\//g, '__').replace(/[^a-z0-9._-]+/g, '-').replace(/^-+|-+$/g, '');
                    let rel = __pkgIndex[key] || __pkgIndex[lower] || __pkgIndex[slug];
                    if (!rel) {
                      rel = (lower.endsWith('.js') || lower.endsWith('.mjs') || lower.endsWith('.wasm'))
                        ? key.replace(/^\/+/, '')
                        : (slug + '/index.mjs');
                    }
                    const url = 'https://noklyr.local/__packages/js/' + rel;
                    if (rel.toLowerCase().endsWith('.wasm')) {
                      const resp = await fetch(url);
                      if (!resp.ok) throw new Error('Failed to load WASM package ' + key + ' (HTTP ' + resp.status + ')');
                      const bytes = await resp.arrayBuffer();
                      return await WebAssembly.instantiate(bytes, {});
                    }
                    return await import(url);
                  };
                  if ($hasFs && typeof NoklyrFs !== 'undefined') {
                    globalThis.fs = {
                      cwd: () => NoklyrFs.cwd(),
                      exists: (p) => NoklyrFs.exists(String(p)),
                      readText: (p) => NoklyrFs.readText(String(p)),
                      writeText: (p, c) => NoklyrFs.writeText(String(p), String(c)),
                      ls: (p = '.') => JSON.parse(NoklyrFs.listDir(String(p))),
                      delete: (p) => NoklyrFs.deleteFile(String(p)),
                    };
                  }
                  try {
                    const args = JSON.parse($safeArgs);
                    const fn = new Function('args', 'return (async () => {\n' + $safeScript + '\n})();');
                    const out = await fn(args);
                    NoklyrHost.resolve(JSON.stringify({ ok: true, engine: 'webview_v8', result: out === undefined ? null : out, logs, assertions }));
                  } catch (err) {
                    NoklyrHost.resolve(JSON.stringify({ ok: false, engine: 'webview_v8', error: err && err.stack ? String(err.stack) : String(err), logs, assertions }));
                  }
                })();
                </script></body></html>
            """.trimIndent()

            webView.loadDataWithBaseURL("https://noklyr.local/", html, "text/html", "UTF-8", null)
        }
    }

    @SuppressLint("SetJavaScriptEnabled", "AddJavascriptInterface")
    private fun runPython(
        sessionId: String,
        script: String,
        argsJson: String,
        pyodideDir: String,
        workspaceDir: String?,
        cwd: String,
        timeoutMs: Long,
        readOnly: Boolean,
        result: MethodChannel.Result,
    ) {
        val pyDir = File(pyodideDir)
        if (!pyDir.exists() || !File(pyDir, "pyodide.js").exists()) {
            result.error("PYODIDE_NOT_INSTALLED", "Pyodide runtime not found in $pyodideDir", null)
            return
        }

        mainHandler.post {
            val done = AtomicBoolean(false)
            val webView = WebView(context)
            val settings = webView.settings
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = false
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            settings.cacheMode = WebSettings.LOAD_NO_CACHE

            val workspaceFile = workspaceDir?.let { File(it) }?.takeIf { it.exists() }
            if (workspaceFile != null) {
                webView.addJavascriptInterface(
                    WorkspaceFsBridge(workspaceFile, cwdRel = cwd, readOnly = readOnly),
                    "NoklyrFs",
                )
            }

            lateinit var timeoutRunnable: Runnable

            fun cleanup() {
                mainHandler.post {
                    activeSandboxSessions.remove(sessionId)
                    mainHandler.removeCallbacks(timeoutRunnable)
                    try {
                        webView.stopLoading()
                        webView.loadUrl("about:blank")
                        webView.removeJavascriptInterface("NoklyrPyHost")
                        webView.removeJavascriptInterface("NoklyrFs")
                        webView.onPause()
                        webView.destroy()
                    } catch (_: Exception) {
                    }
                }
            }

            timeoutRunnable = Runnable {
                if (done.compareAndSet(false, true)) {
                    cleanup()
                    result.error("PYTHON_TIMEOUT", "Python script timed out after ${timeoutMs}ms", null)
                }
            }
            mainHandler.postDelayed(timeoutRunnable, timeoutMs)

            activeSandboxSessions[sessionId] = {
                mainHandler.post {
                    if (done.compareAndSet(false, true)) {
                        cleanup()
                        result.success(
                            JSONObject(
                                mapOf(
                                    "ok" to false,
                                    "engine" to "pyodide",
                                    "cancelled" to true,
                                    "error" to "Cancelled by the user.",
                                    "stdout" to "",
                                    "stderr" to "",
                                ),
                            ).toString(),
                        )
                    }
                }
            }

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
                "NoklyrPyHost",
            )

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
                        if (path.startsWith("/__pyodide/")) {
                            val rel = path.removePrefix("/__pyodide/")
                            return WorkspaceFsBridge.serveConfinedLocalFile(pyDir, rel)
                                ?: WorkspaceFsBridge.forbiddenResponse(404, "Missing Pyodide asset")
                        }
                        return WorkspaceFsBridge.forbiddenResponse(403, "Forbidden")
                    }
                    if (scheme in setOf("http", "https")) {
                        return WorkspaceFsBridge.forbiddenResponse()
                    }
                    return null
                }

                override fun shouldOverrideUrlLoading(
                    view: WebView?,
                    request: WebResourceRequest?,
                ): Boolean = true
            }

            val safeArgs = JSONObject.quote(argsJson).replace("</", "<\\/")
            val safeScript = JSONObject.quote(script).replace("</", "<\\/")
            val cleanCwd = WorkspaceFsBridge.normalizeRel(cwd, baseRel = "/")
            val safeCwd = JSONObject.quote(cleanCwd)
            val hasFs = workspaceFile != null

            val wheelsDir = File(pyDir, "wheels")
            val wheelFiles = if (wheelsDir.isDirectory) {
                wheelsDir.listFiles()
                    ?.filter { it.isFile && (it.name.endsWith(".whl", ignoreCase = true) || it.name.endsWith(".zip", ignoreCase = true)) }
                    ?.map { it.name }
                    ?.sorted()
                    ?: emptyList()
            } else {
                emptyList()
            }
            val installedLockPkgs = mutableListOf<String>()
            val importToPkgObj = JSONObject()
            try {
                val lockFile = File(pyDir, "pyodide-lock.json")
                if (lockFile.isFile) {
                    val lockRoot = JSONObject(lockFile.readText(Charsets.UTF_8))
                    val pkgsObj = lockRoot.optJSONObject("packages")
                    if (pkgsObj != null) {
                        val keys = pkgsObj.keys()
                        while (keys.hasNext()) {
                            val key = keys.next()
                            val meta = pkgsObj.optJSONObject(key) ?: continue
                            val fileName = meta.optString("file_name", "").trim()
                            if (fileName.isEmpty()) continue
                            val localFile = File(pyDir, fileName)
                            if (localFile.isFile) {
                                val pkgName = meta.optString("name", key).ifBlank { key }
                                installedLockPkgs.add(pkgName)
                                val importsArr = meta.optJSONArray("imports")
                                if (importsArr != null) {
                                    for (i in 0 until importsArr.length()) {
                                        val imp = importsArr.optString(i, "").trim()
                                        if (imp.isNotEmpty()) importToPkgObj.put(imp, pkgName)
                                    }
                                }
                            }
                        }
                    }
                }
            } catch (_: Exception) {
            }
            val safeWheelListJson = JSONObject.quote(JSONArray(wheelFiles).toString()).replace("</", "<\\/")
            val safeInstalledLockJson = JSONObject.quote(JSONArray(installedLockPkgs.sorted()).toString()).replace("</", "<\\/")
            val safeImportMapJson = JSONObject.quote(importToPkgObj.toString()).replace("</", "<\\/")

            val html = """
                <!doctype html>
                <html><head>
                  <script src="https://noklyr.local/__pyodide/pyodide.js"></script>
                </head><body><script>
                (async () => {
                  const stdoutLines = [];
                  const stderrLines = [];
                  const readOnlyFs = $readOnly;
                  try {
                    const pyodide = await loadPyodide({
                      indexURL: 'https://noklyr.local/__pyodide/',
                      stdout: (line) => stdoutLines.push(String(line)),
                      stderr: (line) => stderrLines.push(String(line)),
                    });
                    const __wheelFiles = JSON.parse($safeWheelListJson);
                    const __installedLock = JSON.parse($safeInstalledLockJson);
                    const __importMap = JSON.parse($safeImportMapJson);
                    const __loadedWheels = new Set();
                    const __loadWheelFile = async (fileName) => {
                      const clean = String(fileName || '').replace(/^\/+/, '').replace(/^wheels\//, '');
                      if (!clean || __loadedWheels.has(clean)) return true;
                      const url = 'https://noklyr.local/__pyodide/wheels/' + clean;
                      try {
                        await pyodide.loadPackage(url);
                        __loadedWheels.add(clean);
                        return true;
                      } catch (_) {
                        const resp = await fetch(url);
                        if (!resp.ok) throw new Error('Missing wheel ' + clean + ' (HTTP ' + resp.status + ')');
                        const bytes = new Uint8Array(await resp.arrayBuffer());
                        try { pyodide.FS.mkdir('/tmp/noklyr_wheels'); } catch (_) {}
                        try { pyodide.FS.mkdir('/tmp/noklyr_wheels_site'); } catch (_) {}
                        const tmpZip = '/tmp/noklyr_wheels/' + clean;
                        pyodide.FS.writeFile(tmpZip, bytes);
                        pyodide.globals.set('__NOKLYR_WHEEL_ZIP', tmpZip);
                        await pyodide.runPythonAsync(
                          'import sys, zipfile\n' +
                          'with zipfile.ZipFile(__NOKLYR_WHEEL_ZIP, "r") as _zf:\n' +
                          '  _zf.extractall("/tmp/noklyr_wheels_site")\n' +
                          'if "/tmp/noklyr_wheels_site" not in sys.path:\n' +
                          '  sys.path.insert(0, "/tmp/noklyr_wheels_site")\n'
                        );
                        __loadedWheels.add(clean);
                        return true;
                      }
                    };
                    globalThis.noklyrLoadPackage = async (nameOrFile) => {
                      const raw = String(nameOrFile || '').trim();
                      if (!raw) throw new Error('Package name required');
                      const base = raw.replace(/^wheels\//, '');
                      if (__wheelFiles.includes(base)) {
                        return await __loadWheelFile(base);
                      }
                      const lower = raw.toLowerCase();
                      const matchWheel = __wheelFiles.find((w) => w.toLowerCase().startsWith(lower + '-') || w.toLowerCase() === lower);
                      if (matchWheel) {
                        return await __loadWheelFile(matchWheel);
                      }
                      await pyodide.loadPackage(raw);
                      return true;
                    };
                    pyodide.registerJsModule('noklyr_packages', {
                      list_wheels: () => __wheelFiles.slice(),
                      list_installed: () => Array.from(new Set(__installedLock.concat(__wheelFiles))).sort(),
                      load: (name) => globalThis.noklyrLoadPackage(name),
                    });
                    for (const wf of __wheelFiles) {
                      try { await __loadWheelFile(wf); } catch (e) { stderrLines.push('[wheel] ' + wf + ': ' + String(e)); }
                    }
                    const __userScript = $safeScript;
                    try {
                      const pyCode = pyodide.pyimport('pyodide.code');
                      const found = pyCode.find_imports(__userScript).toJs();
                      const toLoad = [];
                      for (const imp of found) {
                        const pkg = __importMap[String(imp)];
                        if (pkg && !toLoad.includes(pkg)) toLoad.push(pkg);
                      }
                      if (toLoad.length > 0) {
                        await pyodide.loadPackage(toLoad);
                      }
                    } catch (_) {}
                    const baseline = {};
                    const b64ToBytes = (b64) => {
                      const bin = atob(b64);
                      const bytes = new Uint8Array(bin.length);
                      for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
                      return bytes;
                    };
                    const bytesToB64 = (bytes) => {
                      let bin = '';
                      const chunk = 0x8000;
                      for (let i = 0; i < bytes.length; i += chunk) {
                        bin += String.fromCharCode.apply(null, bytes.subarray(i, i + chunk));
                      }
                      return btoa(bin);
                    };
                    const ensureDir = (dirPath) => {
                      const parts = dirPath.split('/').filter(Boolean);
                      let cur = '';
                      for (const part of parts) {
                        cur += '/' + part;
                        try { pyodide.FS.mkdir(cur); } catch (_) {}
                      }
                    };
                    ensureDir('/workspace');
                    if ($hasFs && typeof NoklyrFs !== 'undefined') {
                      const snap = JSON.parse(NoklyrFs.snapshotFilesJson());
                      for (const [rel, meta] of Object.entries(snap)) {
                        const full = '/workspace/' + rel;
                        const slash = full.lastIndexOf('/');
                        if (slash > 0) ensureDir(full.slice(0, slash));
                        pyodide.FS.writeFile(full, b64ToBytes(meta.b64));
                        baseline[rel] = meta.b64;
                      }
                      pyodide.registerJsModule('noklyr_fs', {
                        cwd: () => NoklyrFs.cwd(),
                        exists: (p) => NoklyrFs.exists(String(p)),
                        read_text: (p) => NoklyrFs.readText(String(p)),
                        write_text: (p, c) => NoklyrFs.writeText(String(p), String(c)),
                        ls: (p = '.') => JSON.parse(NoklyrFs.listDir(String(p))),
                      });
                    }
                    const cwdPath = '/workspace' + ($safeCwd === '/' ? '' : $safeCwd);
                    ensureDir(cwdPath);
                    pyodide.globals.set('__NOKLYR_ARGS_JSON', $safeArgs);
                    pyodide.globals.set('__NOKLYR_CWD', cwdPath);
                    await pyodide.runPythonAsync('import json, os\nos.chdir(__NOKLYR_CWD)\nNOKLYR_ARGS = json.loads(__NOKLYR_ARGS_JSON)\n');
                    const out = await pyodide.runPythonAsync(__userScript);
                    if ($hasFs && !readOnlyFs && typeof NoklyrFs !== 'undefined') {
                      const syncOut = (fsDir, prefix) => {
                        for (const name of pyodide.FS.readdir(fsDir)) {
                          if (name === '.' || name === '..' || name.startsWith('.')) continue;
                          const full = fsDir + '/' + name;
                          const stat = pyodide.FS.stat(full);
                          const rel = prefix ? prefix + '/' + name : name;
                          if (pyodide.FS.isDir(stat.mode)) {
                            syncOut(full, rel);
                          } else if (pyodide.FS.isFile(stat.mode)) {
                            const bytes = pyodide.FS.readFile(full);
                            const b64 = bytesToB64(bytes);
                            if (baseline[rel] !== b64) {
                              NoklyrFs.writeBase64('/' + rel, b64);
                            }
                          }
                        }
                      };
                      syncOut('/workspace', '');
                    }
                    let resultStr = null;
                    if (out !== undefined && out !== null) {
                      try { resultStr = typeof out === 'string' ? out : String(out); } catch (_) {}
                    }
                    NoklyrPyHost.resolve(JSON.stringify({
                      ok: true,
                      engine: 'pyodide',
                      stdout: stdoutLines.join('\n'),
                      stderr: stderrLines.join('\n'),
                      result: resultStr,
                    }));
                  } catch (err) {
                    NoklyrPyHost.resolve(JSON.stringify({
                      ok: false,
                      engine: 'pyodide',
                      stdout: stdoutLines.join('\n'),
                      stderr: stderrLines.join('\n'),
                      error: err && err.stack ? String(err.stack) : String(err),
                    }));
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

    @SuppressLint("SetJavaScriptEnabled", "AddJavascriptInterface")
    private fun captureRender(
        sessionId: String,
        html: String,
        cssWidth: Int,
        cssHeight: Int,
        waitMs: Long,
        evalJs: String?,
        workspaceDir: String?,
        jsPackagesDir: String?,
        allowedSubfolder: String?,
        basePath: String,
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
            val consoleLogs = mutableListOf<String>()
            val consoleErrors = mutableListOf<String>()
            val consoleWarnings = mutableListOf<String>()
            var omittedConsoleLogs = 0
            var omittedConsoleErrors = 0
            var omittedConsoleWarnings = 0
            val assertions = mutableListOf<Map<String, Any?>>()
            var evalResultText: String? = null
            var container: FrameLayout? = null
            val contentRoot = activity?.findViewById<ViewGroup>(android.R.id.content)

            val workspaceFile = workspaceDir?.let { File(it) }?.takeIf { it.exists() }
            val jsPackagesFile = jsPackagesDir?.let { File(it) }?.takeIf { it.exists() }
            val cleanBasePath = WorkspaceFsBridge.normalizeRel(basePath, baseRel = "/")
            val baseUrl = if (cleanBasePath == "/") {
                "https://noklyr.local/"
            } else {
                "https://noklyr.local$cleanBasePath/"
            }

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

            val pendingRunnables = mutableListOf<Runnable>()
            fun schedule(delayMs: Long, block: () -> Unit): Runnable {
                val r = Runnable { block() }
                pendingRunnables.add(r)
                mainHandler.postDelayed(r, delayMs)
                return r
            }

            fun cleanup() {
                mainHandler.post {
                    activeSandboxSessions.remove(sessionId)
                    for (r in pendingRunnables) {
                        mainHandler.removeCallbacks(r)
                    }
                    pendingRunnables.clear()
                    try {
                        container?.let { frame ->
                            frame.removeView(webView)
                            (frame.parent as? ViewGroup)?.removeView(frame)
                        }
                        webView.stopLoading()
                        webView.loadUrl("about:blank")
                        webView.removeJavascriptInterface("NoklyrPreviewHost")
                        webView.onPause()
                        webView.destroy()
                    } catch (_: Exception) {
                    }
                }
            }

            schedule(15000L) {
                if (done.compareAndSet(false, true)) {
                    cleanup()
                    result.error("PREVIEW_TIMEOUT", "WebView captureRender timed out", null)
                }
            }

            activeSandboxSessions[sessionId] = {
                mainHandler.post {
                    if (done.compareAndSet(false, true)) {
                        cleanup()
                        result.error("PREVIEW_CANCELLED", "WebView captureRender cancelled by user", null)
                    }
                }
            }

            fun clipLine(msg: String): String {
                if (msg.length <= 500) return msg
                val omittedBytes = msg.substring(500).toByteArray(Charsets.UTF_8).size
                return msg.substring(0, 500) + "… [+$omittedBytes bytes omitted]"
            }

            fun finishWithBitmap(domMetricsJson: String) {
                if (!done.compareAndSet(false, true)) return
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
                            "consoleLogs" to consoleLogs.toList(),
                            "consoleErrors" to consoleErrors.toList(),
                            "consoleWarnings" to consoleWarnings.toList(),
                            "omittedConsoleLogs" to omittedConsoleLogs,
                            "omittedConsoleErrors" to omittedConsoleErrors,
                            "omittedConsoleWarnings" to omittedConsoleWarnings,
                            "assertions" to assertions.toList(),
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
                    schedule(80L) { finishWithBitmap(domMetricsJson) }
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
                        schedule(300L) { triggerDraw() }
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

            val evalCompleted = AtomicBoolean(false)
            webView.addJavascriptInterface(
                object {
                    @JavascriptInterface
                    fun onEvalDone(payloadJson: String) {
                        if (!evalCompleted.compareAndSet(false, true)) return
                        mainHandler.post {
                            if (done.get()) return@post
                            try {
                                val obj = JSONObject(payloadJson)
                                evalResultText = obj.opt("result")?.takeUnless { it == JSONObject.NULL }?.toString()
                                val arr = obj.optJSONArray("assertions") ?: JSONArray()
                                for (i in 0 until arr.length()) {
                                    val item = arr.optJSONObject(i) ?: continue
                                    assertions.add(
                                        mapOf(
                                            "ok" to item.optBoolean("ok", false),
                                            "message" to item.optString("message", ""),
                                        ),
                                    )
                                }
                            } catch (_: Exception) {
                                evalResultText = payloadJson
                            }
                            schedule(200L) { probeDomAndCapture() }
                        }
                    }
                },
                "NoklyrPreviewHost",
            )

            webView.webChromeClient = object : WebChromeClient() {
                override fun onConsoleMessage(consoleMessage: ConsoleMessage?): Boolean {
                    val msg = consoleMessage?.message()?.trim().orEmpty()
                    if (msg.isNotEmpty()) {
                        val clipped = clipLine(msg)
                        when (consoleMessage?.messageLevel()) {
                            ConsoleMessage.MessageLevel.ERROR ->
                                if (consoleErrors.size < 30) consoleErrors.add(clipped)
                                else omittedConsoleErrors++
                            ConsoleMessage.MessageLevel.WARNING ->
                                if (consoleWarnings.size < 30) consoleWarnings.add(clipped)
                                else omittedConsoleWarnings++
                            else ->
                                if (consoleLogs.size < 80) consoleLogs.add(clipped)
                                else omittedConsoleLogs++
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
                    val reqUrl = request?.url ?: return null
                    val scheme = reqUrl.scheme?.lowercase()
                    val host = reqUrl.host?.lowercase()
                    if (scheme == "https" && host == "noklyr.local") {
                        val rel = reqUrl.encodedPath ?: (reqUrl.path ?: "/")
                        if (rel.startsWith("/__packages/js/") && jsPackagesFile != null) {
                            val pkgRel = rel.removePrefix("/__packages/js/")
                            return WorkspaceFsBridge.serveConfinedLocalFile(jsPackagesFile, pkgRel)
                                ?: WorkspaceFsBridge.forbiddenResponse(404, "Missing JS package asset")
                        }
                        if (workspaceFile != null && !allowedSubfolder.isNullOrBlank()) {
                            return WorkspaceFsBridge.serveConfinedSubfolder(
                                workspaceRoot = workspaceFile,
                                allowedSubfolderRel = allowedSubfolder,
                                rawRequestPath = rel,
                            )
                        }
                        return WorkspaceFsBridge.forbiddenResponse(403, "Forbidden")
                    }
                    if (scheme in setOf("http", "https")) {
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

                override fun shouldOverrideUrlLoading(
                    view: WebView?,
                    request: WebResourceRequest?,
                ): Boolean = true

                override fun onPageFinished(view: WebView?, loadedUrl: String?) {
                    if (settled || done.get()) return
                    settled = true
                    schedule(waitMs) {
                        if (done.get()) return@schedule
                        if (evalJs != null) {
                            val safeScript = JSONObject.quote(evalJs).replace("</", "<\\/")
                            val scenarioJs = """
                                (async () => {
                                  window.__noklyrAssertions = window.__noklyrAssertions || [];
                                  window.__test = {
                                    wait: (ms) => new Promise((r) => setTimeout(r, Math.max(0, Number(ms) || 0))),
                                    waitFor: async (sel, timeoutMs = 4000) => {
                                      const deadline = Date.now() + timeoutMs;
                                      while (Date.now() < deadline) {
                                        const el = document.querySelector(String(sel));
                                        if (el) return el;
                                        await window.__test.wait(50);
                                      }
                                      throw new Error('waitFor timed out: ' + sel);
                                    },
                                    click: (sel) => {
                                      const el = document.querySelector(String(sel));
                                      if (!el) throw new Error('click target not found: ' + sel);
                                      el.click();
                                      return true;
                                    },
                                    type: (sel, value) => {
                                      const el = document.querySelector(String(sel));
                                      if (!el) throw new Error('type target not found: ' + sel);
                                      el.value = String(value);
                                      el.dispatchEvent(new Event('input', { bubbles: true }));
                                      el.dispatchEvent(new Event('change', { bubbles: true }));
                                      return true;
                                    },
                                    text: (sel) => {
                                      const el = document.querySelector(String(sel));
                                      return el ? (el.innerText || el.textContent || '').trim() : null;
                                    },
                                    assert: (cond, msg) => {
                                      const ok = !!cond;
                                      window.__noklyrAssertions.push({ ok, message: String(msg || (ok ? 'ok' : 'assertion failed')) });
                                      if (!ok) throw new Error('AssertionError: ' + (msg || 'assertion failed'));
                                    },
                                  };
                                  try {
                                    const fn = new Function('return (async () => {\n' + $safeScript + '\n})();');
                                    const res = await fn();
                                    const resultStr = res === undefined ? 'ok' : (typeof res === 'string' ? res : JSON.stringify(res));
                                    NoklyrPreviewHost.onEvalDone(JSON.stringify({ result: resultStr, assertions: window.__noklyrAssertions }));
                                  } catch (e) {
                                    NoklyrPreviewHost.onEvalDone(JSON.stringify({
                                      result: 'EVAL_ERROR: ' + (e && e.message ? e.message : String(e)),
                                      assertions: window.__noklyrAssertions,
                                    }));
                                  }
                                })();
                            """.trimIndent()
                            webView.evaluateJavascript(scenarioJs, null)
                            schedule(8000L) {
                                if (evalCompleted.compareAndSet(false, true) && !done.get()) {
                                    evalResultText = "EVAL_TIMEOUT"
                                    probeDomAndCapture()
                                }
                            }
                        } else {
                            probeDomAndCapture()
                        }
                    }
                }

                override fun onReceivedError(
                    view: WebView?,
                    request: WebResourceRequest?,
                    error: WebResourceError?,
                ) {
                    if (request?.isForMainFrame == true) {
                        val msg = clipLine(error?.description?.toString() ?: "Main frame load error")
                        if (consoleErrors.size < 30) {
                            consoleErrors.add(msg)
                        } else {
                            omittedConsoleErrors++
                        }
                    }
                }
            }

            webView.loadDataWithBaseURL(baseUrl, html, "text/html", "UTF-8", null)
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
