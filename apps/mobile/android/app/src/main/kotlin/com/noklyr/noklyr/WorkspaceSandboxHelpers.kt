package com.noklyr.noklyr

import android.util.Base64
import android.webkit.JavascriptInterface
import android.webkit.WebResourceResponse
import java.io.ByteArrayInputStream
import java.io.File
import java.io.FileInputStream
import org.json.JSONArray
import org.json.JSONObject

/**
 * Confined filesystem bridge exposed as `NoklyrFs` to local WebView JS and
 * Pyodide Python sandboxes. Rejects `..` segments, encoded separators, control
 * bytes, and symlink escapes outside [workspaceRoot].
 */
class WorkspaceFsBridge(
    private val workspaceRoot: File,
    cwdRel: String = "/",
    private val readOnly: Boolean = false,
) {
    private val canonicalRoot: File = workspaceRoot.canonicalFile
    private val normalizedCwd: String = normalizeRel(cwdRel, baseRel = "/")

    @JavascriptInterface
    fun cwd(): String = normalizedCwd

    @JavascriptInterface
    fun exists(rawPath: String): Boolean {
        val target = resolveConfined(rawPath) ?: return false
        return target.exists()
    }

    @JavascriptInterface
    fun readText(rawPath: String): String {
        val target = resolveConfined(rawPath)
            ?: throw SecurityException("Access denied outside workspace: $rawPath")
        if (!target.exists() || !target.isFile) {
            throw IllegalArgumentException("File not found: $rawPath")
        }
        return target.readText(Charsets.UTF_8)
    }

    @JavascriptInterface
    fun writeText(rawPath: String, content: String): Boolean {
        if (readOnly) {
            throw SecurityException("Workspace is locked read-only.")
        }
        val target = resolveConfined(rawPath)
            ?: throw SecurityException("Access denied outside workspace: $rawPath")
        target.parentFile?.mkdirs()
        target.writeText(content, Charsets.UTF_8)
        return true
    }

    @JavascriptInterface
    fun readBase64(rawPath: String): String {
        val target = resolveConfined(rawPath)
            ?: throw SecurityException("Access denied outside workspace: $rawPath")
        if (!target.exists() || !target.isFile) {
            throw IllegalArgumentException("File not found: $rawPath")
        }
        return Base64.encodeToString(target.readBytes(), Base64.NO_WRAP)
    }

    @JavascriptInterface
    fun writeBase64(rawPath: String, base64Content: String): Boolean {
        if (readOnly) {
            throw SecurityException("Workspace is locked read-only.")
        }
        val target = resolveConfined(rawPath)
            ?: throw SecurityException("Access denied outside workspace: $rawPath")
        target.parentFile?.mkdirs()
        val bytes = Base64.decode(base64Content, Base64.DEFAULT)
        target.writeBytes(bytes)
        return true
    }

    @JavascriptInterface
    fun deleteFile(rawPath: String): Boolean {
        if (readOnly) {
            throw SecurityException("Workspace is locked read-only.")
        }
        val target = resolveConfined(rawPath)
            ?: throw SecurityException("Access denied outside workspace: $rawPath")
        if (target.canonicalFile == canonicalRoot) return false
        return target.deleteRecursively()
    }

    @JavascriptInterface
    fun listDir(rawPath: String): String {
        val target = resolveConfined(rawPath.ifBlank { "." })
            ?: throw SecurityException("Access denied outside workspace: $rawPath")
        if (!target.exists()) return "[]"
        if (!target.isDirectory) return JSONArray(listOf(target.name)).toString()
        val items = target.listFiles()
            ?.sortedBy { it.name.lowercase() }
            ?.map { if (it.isDirectory) "${it.name}/" else it.name }
            ?: emptyList()
        return JSONArray(items).toString()
    }

    /**
     * Captures a bounded snapshot of workspace files (<= 2 MB each, max 200)
     * as JSON `{ "rel/path": { "b64": "...", "mtime": 123 } }` so Pyodide can
     * materialize `/workspace` in Emscripten MEMFS completely offline.
     */
    @JavascriptInterface
    fun snapshotFilesJson(): String {
        val obj = JSONObject()
        var count = 0
        fun walk(dir: File, prefix: String) {
            if (count >= 200) return
            val children = dir.listFiles()?.sortedBy { it.name.lowercase() } ?: return
            for (child in children) {
                if (count >= 200) break
                val name = child.name
                if (name.startsWith(".")) continue
                val canon = try {
                    child.canonicalFile
                } catch (_: Exception) {
                    continue
                }
                val inside = canon == canonicalRoot ||
                    canon.path.startsWith(canonicalRoot.path + File.separator)
                if (!inside) continue
                val rel = if (prefix.isEmpty()) name else "$prefix/$name"
                if (child.isDirectory) {
                    walk(child, rel)
                } else if (child.isFile && child.length() <= 2L * 1024L * 1024L) {
                    val entry = JSONObject()
                    entry.put("b64", Base64.encodeToString(child.readBytes(), Base64.NO_WRAP))
                    entry.put("mtime", child.lastModified())
                    obj.put(rel, entry)
                    count++
                }
            }
        }
        if (canonicalRoot.exists()) walk(canonicalRoot, "")
        return obj.toString()
    }

    fun resolveConfined(rawPath: String): File? {
        if (rawPath.contains('\u0000')) return null
        val norm = try {
            normalizeRel(rawPath, baseRel = normalizedCwd)
        } catch (_: IllegalArgumentException) {
            return null
        }
        val relParts = norm.split('/').filter { it.isNotEmpty() }
        val candidate = if (relParts.isEmpty()) {
            canonicalRoot
        } else {
            File(canonicalRoot, relParts.joinToString(File.separator))
        }
        var probe: File? = candidate
        while (probe != null) {
            if (probe.exists()) {
                val resolved = probe.canonicalFile
                val inside = resolved == canonicalRoot ||
                    resolved.path.startsWith(canonicalRoot.path + File.separator)
                return if (inside) candidate else null
            }
            if (probe == canonicalRoot) break
            probe = probe.parentFile
        }
        return candidate
    }

    companion object {
        private val encodedControlRegex = Regex("%(?:0[0-9a-fA-F]|1[0-9a-fA-F]|7[fF])")
        private val encodedSeparatorRegex = Regex("%(?:2[fF]|5[cC])")
        private val hexByteRegex = Regex("%([0-9a-fA-F]{2})")

        private fun hasControlChar(s: String): Boolean =
            s.any { it.code <= 0x1F || it.code == 0x7F }

        private fun decodePercentSafe(s: String): String =
            hexByteRegex.replace(s) { match ->
                val code = match.groupValues[1].toInt(16)
                code.toChar().toString()
            }

        private fun validateRawPathSecurity(raw: String) {
            val trimmed = raw.trim()
            if (hasControlChar(trimmed)) {
                throw IllegalArgumentException("Control characters are forbidden in path")
            }
            var cur = trimmed
            for (pass in 0 until 3) {
                if (encodedControlRegex.containsMatchIn(cur)) {
                    throw IllegalArgumentException("Encoded control characters are forbidden")
                }
                if (encodedSeparatorRegex.containsMatchIn(cur)) {
                    throw IllegalArgumentException("Encoded path separators are forbidden")
                }
                for (seg in cur.replace('\\', '/').split('/')) {
                    if (seg == "..") {
                        throw IllegalArgumentException("Path traversal '..' is forbidden")
                    }
                }
                val dec = decodePercentSafe(cur)
                if (dec == cur) break
                if (hasControlChar(dec)) {
                    throw IllegalArgumentException("Decoded control characters are forbidden")
                }
                for (seg in dec.replace('\\', '/').split('/')) {
                    if (seg == "..") {
                        throw IllegalArgumentException("Path traversal '..' is forbidden")
                    }
                }
                cur = dec
            }
        }

        fun normalizeRel(raw: String, baseRel: String): String {
            validateRawPathSecurity(raw)
            val cleaned = raw.trim().replace('\\', '/')
            val parts = mutableListOf<String>()
            if (!cleaned.startsWith("/")) {
                parts.addAll(baseRel.split('/').filter { it.isNotEmpty() })
            }
            for (seg in cleaned.split('/')) {
                if (seg.isEmpty() || seg == ".") continue
                if (seg == "..") {
                    throw IllegalArgumentException("Path traversal '..' is forbidden")
                }
                parts.add(seg)
            }
            return if (parts.isEmpty()) "/" else "/" + parts.joinToString("/")
        }

        /**
         * Strictly serves local assets for WebView preview/test ONLY within an
         * explicitly authorized subfolder (`/minigames/<slug>`, `/projects/<slug>`,
         * or `/artifacts`), blocking `/SOUL.md`, `/MEMORY.md`, `/skills/`, `/plans/`,
         * sibling projects, traversal sequences, and symlink escapes with 403.
         */
        fun serveConfinedSubfolder(
            workspaceRoot: File,
            allowedSubfolderRel: String,
            rawRequestPath: String,
            corsOrigin: String = "https://noklyr.local",
        ): WebResourceResponse {
            val cleanSubfolder = try {
                normalizeRel(allowedSubfolderRel, baseRel = "/")
            } catch (_: IllegalArgumentException) {
                return forbiddenResponse(403, "Forbidden")
            }
            val subSegs = cleanSubfolder.split('/').filter { it.isNotEmpty() }
            val allowedPrefix = (subSegs.size >= 2 && (subSegs[0] == "minigames" || subSegs[0] == "projects" || subSegs[0] == "extensions")) ||
                (subSegs.isNotEmpty() && subSegs[0] == "artifacts")
            if (!allowedPrefix) {
                return forbiddenResponse(403, "Forbidden")
            }

            val canonWorkspace = try {
                workspaceRoot.canonicalFile
            } catch (_: Exception) {
                return forbiddenResponse(403, "Forbidden")
            }
            val allowedDir = try {
                File(canonWorkspace, subSegs.joinToString(File.separator)).canonicalFile
            } catch (_: Exception) {
                return forbiddenResponse(403, "Forbidden")
            }
            if (!allowedDir.path.startsWith(canonWorkspace.path + File.separator)) {
                return forbiddenResponse(403, "Forbidden")
            }

            val pathOnly = rawRequestPath.substringBefore('?').substringBefore('#')
            val cleanReq = try {
                normalizeRel(pathOnly, baseRel = "/")
            } catch (_: IllegalArgumentException) {
                return forbiddenResponse(403, "Forbidden")
            }

            val insideSubfolder =
                cleanReq == cleanSubfolder || cleanReq.startsWith("$cleanSubfolder/")
            if (!insideSubfolder) {
                return forbiddenResponse(403, "Forbidden")
            }

            val relInside = cleanReq.removePrefix(cleanSubfolder).ifEmpty { "/" }
            return serveConfinedLocalFile(allowedDir, relInside, corsOrigin = corsOrigin)
                ?: forbiddenResponse(404, "Not Found")
        }

        fun serveConfinedLocalFile(
            baseDir: File,
            rawRelPath: String,
            corsOrigin: String = "https://noklyr.local",
        ): WebResourceResponse? {
            try {
                validateRawPathSecurity(rawRelPath)
            } catch (_: IllegalArgumentException) {
                return forbiddenResponse(403, "Forbidden")
            }
            val pathOnly = rawRelPath.substringBefore('?').substringBefore('#')
            val parts = pathOnly.replace('\\', '/').split('/')
            val safeParts = mutableListOf<String>()
            for (seg in parts) {
                if (seg.isEmpty() || seg == ".") continue
                if (seg == "..") return forbiddenResponse(403, "Forbidden")
                safeParts.add(seg)
            }
            val canonBase = baseDir.canonicalFile
            var target = if (safeParts.isEmpty()) {
                File(canonBase, "index.html")
            } else {
                File(canonBase, safeParts.joinToString(File.separator))
            }
            if (target.isDirectory) {
                target = File(target, "index.html")
            }
            val canonTarget = try {
                target.canonicalFile
            } catch (_: Exception) {
                return null
            }
            val inside = canonTarget == canonBase ||
                canonTarget.path.startsWith(canonBase.path + File.separator)
            if (!inside) {
                return forbiddenResponse(403, "Forbidden")
            }
            if (!canonTarget.exists() || !canonTarget.isFile) {
                return null
            }
            val (mime, encoding) = mimeAndEncodingFor(canonTarget.name)
            val headers = mapOf(
                "Access-Control-Allow-Origin" to corsOrigin,
                "Cross-Origin-Resource-Policy" to "same-origin",
                "Cache-Control" to "no-store",
            )
            return WebResourceResponse(
                mime,
                encoding,
                200,
                "OK",
                headers,
                FileInputStream(canonTarget),
            )
        }

        fun forbiddenResponse(status: Int = 403, reason: String = "Forbidden"): WebResourceResponse =
            WebResourceResponse(
                "text/plain",
                "utf-8",
                status,
                reason,
                emptyMap(),
                ByteArrayInputStream(ByteArray(0)),
            )

        private fun mimeAndEncodingFor(fileName: String): Pair<String, String?> {
            return when (fileName.substringAfterLast('.', "").lowercase()) {
                "html", "htm" -> "text/html" to "utf-8"
                "js", "mjs" -> "application/javascript" to "utf-8"
                "css" -> "text/css" to "utf-8"
                "json" -> "application/json" to "utf-8"
                "svg" -> "image/svg+xml" to "utf-8"
                "png" -> "image/png" to null
                "jpg", "jpeg" -> "image/jpeg" to null
                "webp" -> "image/webp" to null
                "wasm" -> "application/wasm" to null
                "zip", "whl" -> "application/zip" to null
                "txt", "md", "yaml", "yml", "csv" -> "text/plain" to "utf-8"
                else -> "application/octet-stream" to null
            }
        }
    }
}
