package com.noklyr.noklyr

import android.Manifest
import android.app.ActivityManager
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.provider.CalendarContract
import android.provider.DocumentsContract
import android.provider.Settings
import android.webkit.MimeTypeMap
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Locale
import java.util.TimeZone
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

/**
 * Play-Store-compliant Native Local Phone Harness exposing:
 * - System/security/network audit (without QUERY_ALL_PACKAGES)
 * - Scoped SAF multi-folder storage access (ACTION_OPEN_DOCUMENT_TREE)
 * - Android Calendar read/write operations via CalendarContract
 * - Per-domain modular user preferences stored in SharedPreferences
 */
class DeviceHarnessBridge(
    private val context: Context,
    private val scope: CoroutineScope,
    @Suppress("unused") private val mlKitBridge: MlKitNativeBridge? = null,
) {
    companion object {
        private const val PREFS_NAME = "noklyr_device_harness"
        private const val PREFIX_DOMAIN = "domain_"
        val DOMAIN_KEYS = listOf(
            "audit",
            "files",
            "calendar",
            "contacts",
            "location",
            "system",
            "vision",
        )
    }

    private data class SafRoot(
        val treeUri: Uri,
        val label: String,
        val rootDocId: String,
        val writable: Boolean,
    )

    private data class SafNode(
        val docId: String,
        val name: String,
        val mimeType: String,
        val isDir: Boolean,
        val sizeBytes: Long,
        val modifiedMs: Long,
        val uri: Uri,
    )

    private val mainHandler = Handler(Looper.getMainLooper())

    private fun prefs() =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getPermissionsStatus" -> result.success(getPermissionsStatus())

            "setDomainEnabled" -> {
                val domain = call.argument<String>("domain")?.trim()?.lowercase() ?: ""
                val enabled = call.argument<Boolean>("enabled") ?: true
                result.success(setDomainEnabled(domain, enabled))
            }

            "listSafFolders" -> result.success(listSafFolders())

            "removeSafFolder" -> {
                val uriStr = call.argument<String>("uri")?.trim() ?: ""
                result.success(removeSafFolder(uriStr))
            }

            "openDefaultAssistantSettings" -> {
                openDefaultAssistantSettings()
                result.success(true)
            }

            "getDeviceAudit" -> runIo(result) { getDeviceAudit() }

            "listFiles" -> {
                val path = call.argument<String>("path") ?: ""
                val maxEntries = (call.argument<Int>("maxEntries") ?: 80).coerceIn(1, 300)
                runIo(result) { listFiles(path, maxEntries) }
            }

            "searchFiles" -> {
                val rootPath = call.argument<String>("rootPath") ?: ""
                val query = call.argument<String>("query") ?: ""
                val extension = call.argument<String>("extension") ?: ""
                val minSizeBytes = (call.argument<Number>("minSizeBytes")?.toLong()) ?: 0L
                val limit = (call.argument<Int>("limit") ?: 40).coerceIn(1, 150)
                runIo(result) { searchFiles(rootPath, query, extension, minSizeBytes, limit) }
            }

            "readTextFile" -> {
                val path = call.argument<String>("path") ?: ""
                val maxChars = (call.argument<Int>("maxChars") ?: 16000).coerceIn(256, 64000)
                runIo(result) { readTextFile(path, maxChars) }
            }

            "writeTextFile" -> {
                val path = call.argument<String>("path") ?: ""
                val content = call.argument<String>("content") ?: ""
                val append = call.argument<Boolean>("append") ?: false
                runIo(result) { writeTextFile(path, content, append) }
            }

            "listCalendars" -> runIo(result) { listCalendars() }

            "listCalendarEvents" -> {
                val now = System.currentTimeMillis()
                val startMs = call.argument<Number>("startMs")?.toLong() ?: now
                val endMs = call.argument<Number>("endMs")?.toLong()
                    ?: (now + 7L * 24L * 60L * 60L * 1000L)
                val limit = (call.argument<Int>("limit") ?: 50).coerceIn(1, 200)
                runIo(result) { listCalendarEvents(startMs, endMs, limit) }
            }

            "createCalendarEvent" -> {
                val calendarId = call.argument<Number>("calendarId")?.toLong()
                val title = call.argument<String>("title")?.trim() ?: ""
                val startMs = call.argument<Number>("startMs")?.toLong()
                val endMs = call.argument<Number>("endMs")?.toLong()
                val description = call.argument<String>("description") ?: ""
                val location = call.argument<String>("location") ?: ""
                val allDay = call.argument<Boolean>("allDay") ?: false
                val reminderMinutes = call.argument<Int>("reminderMinutes")
                runIo(result) {
                    createCalendarEvent(
                        calendarId = calendarId,
                        title = title,
                        startMs = startMs,
                        endMs = endMs,
                        description = description,
                        location = location,
                        allDay = allDay,
                        reminderMinutes = reminderMinutes,
                    )
                }
            }

            else -> result.notImplemented()
        }
    }

    private fun runIo(result: MethodChannel.Result, block: () -> Any?) {
        scope.launch(Dispatchers.IO) {
            try {
                val value = block()
                mainHandler.post { result.success(value) }
            } catch (e: SecurityException) {
                mainHandler.post {
                    result.error("PERMISSION_DENIED", e.message ?: "Permission requise", null)
                }
            } catch (e: Exception) {
                mainHandler.post {
                    result.error("DEVICE_HARNESS_ERROR", e.message ?: "Erreur appareil", null)
                }
            }
        }
    }

    fun getDomainPreferences(): Map<String, Boolean> {
        val sp = prefs()
        val out = LinkedHashMap<String, Boolean>(DOMAIN_KEYS.size)
        for (k in DOMAIN_KEYS) {
            out[k] = sp.getBoolean("$PREFIX_DOMAIN$k", true)
        }
        return out
    }

    fun setDomainEnabled(domain: String, enabled: Boolean): Map<String, Any?> {
        if (DOMAIN_KEYS.contains(domain)) {
            prefs().edit().putBoolean("$PREFIX_DOMAIN$domain", enabled).apply()
        }
        return getPermissionsStatus()
    }

    fun getPermissionsStatus(): Map<String, Any?> {
        val safFolders = listSafFolders()
        val calRead = hasPermission(Manifest.permission.READ_CALENDAR)
        val calWrite = hasPermission(Manifest.permission.WRITE_CALENDAR)
        val contactsRead = hasPermission(Manifest.permission.READ_CONTACTS)
        val contactsWrite = hasPermission(Manifest.permission.WRITE_CONTACTS)
        val location = hasPermission(Manifest.permission.ACCESS_FINE_LOCATION) ||
            hasPermission(Manifest.permission.ACCESS_COARSE_LOCATION)
        val mic = hasPermission(Manifest.permission.RECORD_AUDIO)
        val camera = hasPermission(Manifest.permission.CAMERA)
        val notifications = if (Build.VERSION.SDK_INT >= 33) {
            hasPermission(Manifest.permission.POST_NOTIFICATIONS)
        } else {
            NotificationManagerCompat.from(context).areNotificationsEnabled()
        }
        val assistantSetting = Settings.Secure.getString(
            context.contentResolver,
            "assistant",
        ) ?: ""
        val voiceServiceSetting = Settings.Secure.getString(
            context.contentResolver,
            "voice_interaction_service",
        ) ?: ""
        val isDefaultAssistant = assistantSetting.contains(context.packageName) ||
            voiceServiceSetting.contains(context.packageName)

        return mapOf(
            "safFolders" to safFolders,
            "calendarRead" to calRead,
            "calendarWrite" to calWrite,
            "contactsRead" to contactsRead,
            "contactsWrite" to contactsWrite,
            "location" to location,
            "microphone" to mic,
            "camera" to camera,
            "notifications" to notifications,
            "isDefaultAssistant" to isDefaultAssistant,
            "domainOverrides" to getDomainPreferences(),
        )
    }

    private fun hasPermission(permission: String): Boolean =
        ContextCompat.checkSelfPermission(context, permission) == PackageManager.PERMISSION_GRANTED

    private fun openDefaultAssistantSettings() {
        val voiceIntent = Intent(Settings.ACTION_VOICE_INPUT_SETTINGS)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            context.startActivity(voiceIntent)
        } catch (_: Exception) {
            val fallback = Intent(Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(fallback)
        }
    }

    // -------------------------------------------------------------------------
    // SAF Multi-Folder Storage (Play-Store compliant, zero MANAGE_EXTERNAL_STORAGE)
    // -------------------------------------------------------------------------

    private fun currentSafRoots(): List<SafRoot> {
        val perms = context.contentResolver.persistedUriPermissions
            .filter { it.isReadPermission }
        val seenLabels = HashMap<String, Int>()
        val roots = mutableListOf<SafRoot>()
        for (p in perms) {
            val uri = p.uri
            val docId = try {
                DocumentsContract.getTreeDocumentId(uri)
            } catch (_: Exception) {
                uri.lastPathSegment ?: uri.toString()
            }
            val clean = docId.substringAfter(':', docId).trim('/')
            var label = if (clean.isEmpty()) "Dossier" else clean
            val count = (seenLabels[label.lowercase()] ?: 0) + 1
            seenLabels[label.lowercase()] = count
            if (count > 1) {
                label = "$label ($count)"
            }
            roots.add(
                SafRoot(
                    treeUri = uri,
                    label = label,
                    rootDocId = docId,
                    writable = p.isWritePermission,
                ),
            )
        }
        return roots.sortedBy { it.label.lowercase() }
    }

    fun listSafFolders(): List<Map<String, Any?>> =
        currentSafRoots().map { r ->
            mapOf(
                "uri" to r.treeUri.toString(),
                "label" to r.label,
                "docId" to r.rootDocId,
                "writable" to r.writable,
            )
        }

    fun registerSafTreeUri(treeUri: Uri): Map<String, Any?> {
        val rwFlags = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        try {
            context.contentResolver.takePersistableUriPermission(treeUri, rwFlags)
        } catch (_: SecurityException) {
            try {
                context.contentResolver.takePersistableUriPermission(
                    treeUri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION,
                )
            } catch (_: SecurityException) {}
        }
        return getPermissionsStatus()
    }

    fun removeSafFolder(uriString: String): Map<String, Any?> {
        if (uriString.isEmpty()) return getPermissionsStatus()
        val uri = Uri.parse(uriString)
        val rwFlags = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        try {
            context.contentResolver.releasePersistableUriPermission(uri, rwFlags)
        } catch (_: Exception) {
            try {
                context.contentResolver.releasePersistableUriPermission(
                    uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION,
                )
            } catch (_: Exception) {}
        }
        return getPermissionsStatus()
    }

    private fun ensureSafRoots(): List<SafRoot> {
        val roots = currentSafRoots()
        if (roots.isEmpty()) {
            throw SecurityException(
                "Aucun dossier SAF autorisé. Ouvrez Vault -> Phone Harness -> + Ajouter un dossier.",
            )
        }
        return roots
    }

    private fun resolveSafRootAndSegments(rawPath: String): Pair<SafRoot, List<String>> {
        val roots = ensureSafRoots()
        val trimmed = rawPath.trim().trimStart('/')
        if (trimmed.isEmpty()) {
            return Pair(roots.first(), emptyList())
        }
        // Longest label prefix match handles nested root labels like "Download/Noklyr".
        val sortedByLen = roots.sortedByDescending { it.label.length }
        for (root in sortedByLen) {
            if (trimmed.equals(root.label, ignoreCase = true)) {
                return Pair(root, emptyList())
            }
            if (trimmed.lowercase().startsWith("${root.label.lowercase()}/")) {
                val remainder = trimmed.substring(root.label.length + 1)
                val segs = remainder.split('/').filter { it.isNotEmpty() && it != "." }
                validateSegments(segs)
                return Pair(root, segs)
            }
        }
        if (roots.size == 1) {
            val segs = trimmed.split('/').filter { it.isNotEmpty() && it != "." }
            validateSegments(segs)
            return Pair(roots.first(), segs)
        }
        val names = roots.joinToString(", ") { it.label }
        throw IllegalArgumentException(
            "Dossier racine inconnu pour « $rawPath ». Racines SAF autorisées : $names",
        )
    }

    private fun validateSegments(segs: List<String>) {
        if (segs.any { it == ".." }) {
            throw SecurityException("Chemin relatif '..' refusé.")
        }
    }

    private fun resolveDirectContentUri(rawUri: String): Pair<SafRoot, SafNode>? {
        if (!rawUri.startsWith("content://")) return null
        val roots = ensureSafRoots()
        val parsed = Uri.parse(rawUri)
        val matchingRoot = roots.firstOrNull { root ->
            rawUri == root.treeUri.toString() || rawUri.startsWith("${root.treeUri}/")
        } ?: throw SecurityException("URI SAF non autorisé : $rawUri")

        val docId = try {
            DocumentsContract.getDocumentId(parsed)
        } catch (_: Exception) {
            matchingRoot.rootDocId
        }
        val docUri = DocumentsContract.buildDocumentUriUsingTree(matchingRoot.treeUri, docId)
        val node = querySafDocument(docUri, docId) ?: SafNode(
            docId = docId,
            name = matchingRoot.label,
            mimeType = DocumentsContract.Document.MIME_TYPE_DIR,
            isDir = true,
            sizeBytes = 0L,
            modifiedMs = 0L,
            uri = docUri,
        )
        return Pair(matchingRoot, node)
    }

    private fun querySafDocument(docUri: Uri, docId: String): SafNode? {
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        context.contentResolver.query(docUri, projection, null, null, null)?.use { c ->
            if (c.moveToFirst()) {
                val name = c.getString(0) ?: docId
                val mime = c.getString(1) ?: ""
                val size = if (!c.isNull(2)) c.getLong(2) else 0L
                val mod = if (!c.isNull(3)) c.getLong(3) else 0L
                return SafNode(
                    docId = docId,
                    name = name,
                    mimeType = mime,
                    isDir = mime == DocumentsContract.Document.MIME_TYPE_DIR,
                    sizeBytes = size,
                    modifiedMs = mod,
                    uri = docUri,
                )
            }
        }
        return null
    }

    private fun listSafChildren(treeUri: Uri, parentDocId: String): List<SafNode> {
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentDocId)
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        val out = mutableListOf<SafNode>()
        context.contentResolver.query(childrenUri, projection, null, null, null)?.use { c ->
            while (c.moveToNext()) {
                val childDocId = c.getString(0) ?: continue
                val name = c.getString(1) ?: continue
                val mime = c.getString(2) ?: ""
                val size = if (!c.isNull(3)) c.getLong(3) else 0L
                val mod = if (!c.isNull(4)) c.getLong(4) else 0L
                out.add(
                    SafNode(
                        docId = childDocId,
                        name = name,
                        mimeType = mime,
                        isDir = mime == DocumentsContract.Document.MIME_TYPE_DIR,
                        sizeBytes = size,
                        modifiedMs = mod,
                        uri = DocumentsContract.buildDocumentUriUsingTree(treeUri, childDocId),
                    ),
                )
            }
        }
        return out
    }

    private fun findChildByName(children: List<SafNode>, name: String): SafNode? =
        children.firstOrNull { it.name == name }
            ?: children.firstOrNull { it.name.equals(name, ignoreCase = true) }

    private fun resolveExistingSafNode(rawPath: String): Triple<SafRoot, String, SafNode> {
        val trimmed = rawPath.trim()
        resolveDirectContentUri(trimmed)?.let { (root, node) ->
            return Triple(root, root.label, node)
        }
        val (root, segs) = resolveSafRootAndSegments(trimmed)
        if (segs.isEmpty()) {
            val rootUri = DocumentsContract.buildDocumentUriUsingTree(root.treeUri, root.rootDocId)
            val rootNode = SafNode(
                docId = root.rootDocId,
                name = root.label,
                mimeType = DocumentsContract.Document.MIME_TYPE_DIR,
                isDir = true,
                sizeBytes = 0L,
                modifiedMs = 0L,
                uri = rootUri,
            )
            return Triple(root, root.label, rootNode)
        }
        var currentDocId = root.rootDocId
        var currentNode: SafNode? = null
        val pathParts = mutableListOf(root.label)
        for ((idx, seg) in segs.withIndex()) {
            val child = findChildByName(listSafChildren(root.treeUri, currentDocId), seg)
                ?: throw IllegalArgumentException("Introuvable dans SAF : $rawPath")
            pathParts.add(child.name)
            if (idx < segs.lastIndex && !child.isDir) {
                throw IllegalArgumentException("${child.name} n'est pas un dossier.")
            }
            currentDocId = child.docId
            currentNode = child
        }
        return Triple(root, pathParts.joinToString("/"), currentNode!!)
    }

    private fun listFiles(rawPath: String, maxEntries: Int): Map<String, Any?> {
        val trimmed = rawPath.trim()
        val roots = ensureSafRoots()
        if (trimmed.isEmpty() || trimmed == "/") {
            val entries = roots.take(maxEntries).map { r ->
                mapOf(
                    "name" to r.label,
                    "path" to r.label,
                    "uri" to r.treeUri.toString(),
                    "isDir" to true,
                    "writable" to r.writable,
                    "sizeBytes" to 0L,
                    "modifiedMs" to 0L,
                )
            }
            return mapOf(
                "path" to "/",
                "totalChildren" to roots.size,
                "truncated" to (roots.size > maxEntries),
                "entries" to entries,
            )
        }

        val (root, resolvedPath, target) = resolveExistingSafNode(trimmed)
        if (!target.isDir) {
            throw IllegalArgumentException("Dossier introuvable : $resolvedPath")
        }
        val children = listSafChildren(root.treeUri, target.docId)
            .sortedWith(compareBy<SafNode>({ !it.isDir }, { it.name.lowercase() }))
        val entries = children.take(maxEntries).map { node ->
            mapOf(
                "name" to node.name,
                "path" to "$resolvedPath/${node.name}",
                "uri" to node.uri.toString(),
                "isDir" to node.isDir,
                "mimeType" to node.mimeType,
                "sizeBytes" to if (node.isDir) 0L else node.sizeBytes,
                "modifiedMs" to node.modifiedMs,
            )
        }
        return mapOf(
            "path" to resolvedPath,
            "totalChildren" to children.size,
            "truncated" to (children.size > maxEntries),
            "entries" to entries,
        )
    }

    private fun searchFiles(
        rootPath: String,
        query: String,
        extension: String,
        minSizeBytes: Long,
        limit: Int,
    ): List<Map<String, Any?>> {
        val roots = ensureSafRoots()
        val startTargets: List<Triple<SafRoot, String, SafNode>> =
            if (rootPath.trim().isEmpty() || rootPath.trim() == "/") {
                roots.map { r ->
                    val rootUri = DocumentsContract.buildDocumentUriUsingTree(r.treeUri, r.rootDocId)
                    Triple(
                        r,
                        r.label,
                        SafNode(
                            docId = r.rootDocId,
                            name = r.label,
                            mimeType = DocumentsContract.Document.MIME_TYPE_DIR,
                            isDir = true,
                            sizeBytes = 0L,
                            modifiedMs = 0L,
                            uri = rootUri,
                        ),
                    )
                }
            } else {
                listOf(resolveExistingSafNode(rootPath))
            }

        val q = query.trim().lowercase()
        val ext = extension.trim().lowercase().removePrefix(".")
        val matches = mutableListOf<Map<String, Any?>>()
        var visitedDirs = 0

        fun walk(treeUri: Uri, dirDocId: String, logicalPath: String, depth: Int) {
            if (depth > 5 || matches.size >= limit || visitedDirs >= 250) return
            visitedDirs++
            val children = listSafChildren(treeUri, dirDocId)
            for (node in children) {
                if (matches.size >= limit) return
                val childPath = "$logicalPath/${node.name}"
                if (node.isDir) {
                    walk(treeUri, node.docId, childPath, depth + 1)
                } else {
                    if (node.sizeBytes < minSizeBytes) continue
                    if (q.isNotEmpty() && !node.name.lowercase().contains(q)) continue
                    val nodeExt = node.name.substringAfterLast('.', "").lowercase()
                    if (ext.isNotEmpty() && nodeExt != ext) continue
                    matches.add(
                        mapOf(
                            "name" to node.name,
                            "path" to childPath,
                            "uri" to node.uri.toString(),
                            "mimeType" to node.mimeType,
                            "sizeBytes" to node.sizeBytes,
                            "modifiedMs" to node.modifiedMs,
                        ),
                    )
                }
            }
        }

        for ((root, logicalPath, node) in startTargets) {
            if (matches.size >= limit) break
            if (node.isDir) {
                walk(root.treeUri, node.docId, logicalPath, 0)
            }
        }
        return matches
    }

    private fun readTextFile(rawPath: String, maxChars: Int): Map<String, Any?> {
        if (rawPath.trim().isEmpty()) {
            throw IllegalArgumentException("path est obligatoire.")
        }
        val (_, resolvedPath, node) = resolveExistingSafNode(rawPath)
        if (node.isDir) {
            throw IllegalArgumentException("$resolvedPath est un dossier.")
        }
        val maxReadBytes = (maxChars * 4L).coerceAtMost(262_144L).toInt()
        val bytes = context.contentResolver.openInputStream(node.uri)?.use { input ->
            val buf = ByteArray(maxReadBytes)
            var total = 0
            while (total < maxReadBytes) {
                val n = input.read(buf, total, maxReadBytes - total)
                if (n <= 0) break
                total += n
            }
            buf.copyOf(total)
        } ?: throw IllegalStateException("Impossible d'ouvrir le fichier : $resolvedPath")

        val full = String(bytes, Charsets.UTF_8)
        val truncated = node.sizeBytes > maxReadBytes || full.length > maxChars
        val content = if (full.length > maxChars) full.substring(0, maxChars) else full
        return mapOf(
            "path" to resolvedPath,
            "uri" to node.uri.toString(),
            "sizeBytes" to node.sizeBytes,
            "truncated" to truncated,
            "content" to content,
        )
    }

    private fun inferMimeType(fileName: String, fallback: String = "text/plain"): String {
        val ext = fileName.substringAfterLast('.', "").lowercase()
        return when (ext) {
            "md", "markdown" -> "text/markdown"
            "txt", "log", "env", "conf", "yaml", "yml", "toml" -> "text/plain"
            "json" -> "application/json"
            "csv" -> "text/csv"
            "html", "htm" -> "text/html"
            "png" -> "image/png"
            "jpg", "jpeg" -> "image/jpeg"
            "webp" -> "image/webp"
            else -> MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) ?: fallback
        }
    }

    private fun writeTextFile(rawPath: String, content: String, append: Boolean): Map<String, Any?> {
        val trimmed = rawPath.trim()
        if (trimmed.isEmpty()) {
            throw IllegalArgumentException("path est obligatoire.")
        }
        val direct = resolveDirectContentUri(trimmed)
        if (direct != null) {
            val (root, node) = direct
            if (!root.writable) {
                throw SecurityException("Dossier SAF en lecture seule (${root.label}).")
            }
            if (node.isDir) {
                throw IllegalArgumentException("Impossible d'écrire sur un dossier.")
            }
            writeBytesToDocumentUri(node.uri, content.toByteArray(Charsets.UTF_8), append)
            val refreshed = querySafDocument(node.uri, node.docId)
            return mapOf(
                "status" to "written",
                "path" to node.name,
                "uri" to node.uri.toString(),
                "sizeBytes" to (refreshed?.sizeBytes ?: content.length.toLong()),
            )
        }

        val (root, segs) = resolveSafRootAndSegments(trimmed)
        if (!root.writable) {
            throw SecurityException("Dossier SAF en lecture seule (${root.label}).")
        }
        if (segs.isEmpty()) {
            throw IllegalArgumentException("Nom de fichier requis dans ${root.label}.")
        }
        val resolver = context.contentResolver
        var currentDocId = root.rootDocId
        val pathParts = mutableListOf(root.label)

        for (i in 0 until segs.lastIndex) {
            val dirSeg = segs[i]
            val existing = findChildByName(listSafChildren(root.treeUri, currentDocId), dirSeg)
            if (existing != null) {
                if (!existing.isDir) {
                    throw IllegalArgumentException("${existing.name} existe déjà en tant que fichier.")
                }
                currentDocId = existing.docId
                pathParts.add(existing.name)
            } else {
                val parentUri = DocumentsContract.buildDocumentUriUsingTree(root.treeUri, currentDocId)
                val createdDirUri = DocumentsContract.createDocument(
                    resolver,
                    parentUri,
                    DocumentsContract.Document.MIME_TYPE_DIR,
                    dirSeg,
                ) ?: throw IllegalStateException("Impossible de créer le dossier SAF : $dirSeg")
                currentDocId = DocumentsContract.getDocumentId(createdDirUri)
                pathParts.add(dirSeg)
            }
        }

        val fileName = segs.last()
        val existingFile = findChildByName(listSafChildren(root.treeUri, currentDocId), fileName)
        val fileUri: Uri
        val fileDocId: String
        if (existingFile != null) {
            if (existingFile.isDir) {
                throw IllegalArgumentException("${existingFile.name} est un dossier.")
            }
            fileUri = existingFile.uri
            fileDocId = existingFile.docId
        } else {
            val parentUri = DocumentsContract.buildDocumentUriUsingTree(root.treeUri, currentDocId)
            val createdUri = DocumentsContract.createDocument(
                resolver,
                parentUri,
                inferMimeType(fileName),
                fileName,
            ) ?: throw IllegalStateException("Impossible de créer le fichier SAF : $fileName")
            fileUri = createdUri
            fileDocId = DocumentsContract.getDocumentId(createdUri)
        }
        pathParts.add(fileName)

        writeBytesToDocumentUri(fileUri, content.toByteArray(Charsets.UTF_8), append)
        val refreshed = querySafDocument(fileUri, fileDocId)
        return mapOf(
            "status" to "written",
            "path" to pathParts.joinToString("/"),
            "uri" to fileUri.toString(),
            "sizeBytes" to (refreshed?.sizeBytes ?: content.length.toLong()),
        )
    }

    private fun writeBytesToDocumentUri(docUri: Uri, data: ByteArray, append: Boolean) {
        val resolver = context.contentResolver
        if (append) {
            try {
                resolver.openOutputStream(docUri, "wa")?.use { out ->
                    out.write(data)
                    out.flush()
                    return
                }
            } catch (_: Exception) {}
            val existingBytes = resolver.openInputStream(docUri)?.use { it.readBytes() } ?: ByteArray(0)
            val combined = existingBytes + data
            writeTruncatedBytes(docUri, combined)
        } else {
            writeTruncatedBytes(docUri, data)
        }
    }

    private fun writeTruncatedBytes(docUri: Uri, data: ByteArray) {
        val resolver = context.contentResolver
        try {
            resolver.openOutputStream(docUri, "wt")?.use { out ->
                out.write(data)
                out.flush()
                return
            }
        } catch (_: Exception) {}
        resolver.openOutputStream(docUri, "w")?.use { out ->
            out.write(data)
            out.flush()
        } ?: throw IllegalStateException("Impossible d'ouvrir le fichier SAF en écriture.")
    }

    internal fun resolveFileToLocalTemp(rawPath: String): Pair<File, Boolean> {
        val trimmed = rawPath.trim()
        if (trimmed.isEmpty()) throw IllegalArgumentException("path est obligatoire.")
        if (trimmed.startsWith("${context.cacheDir.canonicalPath}${File.separator}")) {
            val cached = File(trimmed).canonicalFile
            if (!cached.exists() || !cached.isFile) {
                throw IllegalArgumentException("Fichier introuvable : $trimmed")
            }
            return Pair(cached, false)
        }
        val (_, _, node) = resolveExistingSafNode(trimmed)
        if (node.isDir) {
            throw IllegalArgumentException("$trimmed est un dossier.")
        }
        val ext = node.name.substringAfterLast('.', "tmp")
        val tmp = File(context.cacheDir, "vision_${System.currentTimeMillis()}.$ext")
        context.contentResolver.openInputStream(node.uri)?.use { input ->
            tmp.outputStream().use { output -> input.copyTo(output, bufferSize = 16384) }
        } ?: throw IllegalStateException("Impossible de lire $trimmed")
        return Pair(tmp, true)
    }

    internal fun writeBytesToSafOrCache(
        outputPath: String?,
        defaultFileName: String,
        mimeType: String,
        bytes: ByteArray,
    ): Map<String, Any?> {
        val target = outputPath?.trim().orEmpty()
        if (target.isNotEmpty()) {
            val (root, segs) = resolveSafRootAndSegments(target)
            if (!root.writable) {
                throw SecurityException("Dossier SAF en lecture seule (${root.label}).")
            }
            if (segs.isEmpty()) {
                throw IllegalArgumentException("Nom de fichier requis dans ${root.label}.")
            }
            val resolver = context.contentResolver
            var currentDocId = root.rootDocId
            val pathParts = mutableListOf(root.label)
            for (i in 0 until segs.lastIndex) {
                val seg = segs[i]
                val existing = findChildByName(listSafChildren(root.treeUri, currentDocId), seg)
                if (existing != null) {
                    currentDocId = existing.docId
                } else {
                    val parentUri = DocumentsContract.buildDocumentUriUsingTree(root.treeUri, currentDocId)
                    val created = DocumentsContract.createDocument(
                        resolver,
                        parentUri,
                        DocumentsContract.Document.MIME_TYPE_DIR,
                        seg,
                    ) ?: throw IllegalStateException("Impossible de créer $seg")
                    currentDocId = DocumentsContract.getDocumentId(created)
                }
                pathParts.add(seg)
            }
            val name = segs.last()
            val existingFile = findChildByName(listSafChildren(root.treeUri, currentDocId), name)
            val docUri = existingFile?.uri ?: DocumentsContract.createDocument(
                resolver,
                DocumentsContract.buildDocumentUriUsingTree(root.treeUri, currentDocId),
                inferMimeType(name, fallback = mimeType),
                name,
            ) ?: throw IllegalStateException("Impossible de créer $name")
            writeTruncatedBytes(docUri, bytes)
            pathParts.add(name)
            return mapOf(
                "status" to "written",
                "path" to pathParts.joinToString("/"),
                "uri" to docUri.toString(),
                "sizeBytes" to bytes.size,
            )
        }
        val outDir = File(context.cacheDir, "generated").apply { mkdirs() }
        val file = File(outDir, defaultFileName)
        file.writeBytes(bytes)
        return mapOf(
            "status" to "written",
            "path" to file.absolutePath,
            "sizeBytes" to bytes.size,
        )
    }

    // -------------------------------------------------------------------------
    // Play-Store-safe Device Security & Telemetry Audit
    // -------------------------------------------------------------------------

    private fun getDeviceAudit(): Map<String, Any?> {
        val batteryIntent = context.registerReceiver(
            null,
            IntentFilter(Intent.ACTION_BATTERY_CHANGED),
        )
        val level = batteryIntent?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = batteryIntent?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
        val pct = if (level >= 0 && scale > 0) ((level * 100f) / scale).toInt() else -1
        val plugged = batteryIntent?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0
        val tempTenths = batteryIntent?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, -1) ?: -1

        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
        val memInfo = ActivityManager.MemoryInfo()
        am?.getMemoryInfo(memInfo)

        val storageRoot = Environment.getExternalStorageDirectory()
        val statFs = StatFs(storageRoot.path)
        val totalBytes = statFs.totalBytes
        val availBytes = statFs.availableBytes
        val usedBytes = (totalBytes - availBytes).coerceAtLeast(0L)
        val usedPct = if (totalBytes > 0) ((usedBytes * 100.0) / totalBytes).toInt() else 0

        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        val activeNet = cm?.activeNetwork
        val caps = if (activeNet != null) cm.getNetworkCapabilities(activeNet) else null
        val transports = mutableListOf<String>()
        if (caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true) transports.add("wifi")
        if (caps?.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) == true) transports.add("cellular")
        if (caps?.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) == true) transports.add("ethernet")
        val vpnActive = caps?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true
        val metered = cm?.isActiveNetworkMetered ?: false

        return mapOf(
            "device" to mapOf(
                "manufacturer" to Build.MANUFACTURER,
                "model" to Build.MODEL,
                "brand" to Build.BRAND,
                "androidVersion" to Build.VERSION.RELEASE,
                "sdkInt" to Build.VERSION.SDK_INT,
                "securityPatch" to Build.VERSION.SECURITY_PATCH,
            ),
            "battery" to mapOf(
                "levelPercent" to pct,
                "isCharging" to (plugged != 0),
                if (tempTenths > 0) "temperatureC" to (tempTenths / 10.0) else "temperatureC" to null,
            ),
            "memory" to mapOf(
                "totalMb" to (memInfo.totalMem / (1024L * 1024L)),
                "availMb" to (memInfo.availMem / (1024L * 1024L)),
                "lowMemory" to memInfo.lowMemory,
            ),
            "storage" to mapOf(
                "rootPath" to storageRoot.absolutePath,
                "totalGb" to String.format(Locale.US, "%.1f", totalBytes / 1_073_741_824.0),
                "freeGb" to String.format(Locale.US, "%.1f", availBytes / 1_073_741_824.0),
                "usedPercent" to usedPct,
                "authorizedSafFolders" to listSafFolders(),
            ),
            "network" to mapOf(
                "transports" to transports,
                "vpnActive" to vpnActive,
                "metered" to metered,
            ),
            "permissions" to getPermissionsStatus(),
        )
    }

    // -------------------------------------------------------------------------
    // Android Calendar (CalendarContract)
    // -------------------------------------------------------------------------

    private fun ensureCalendarPermission(write: Boolean) {
        if (!hasPermission(Manifest.permission.READ_CALENDAR)) {
            throw SecurityException("Permission READ_CALENDAR refusée. Autorisez le calendrier dans Vault.")
        }
        if (write && !hasPermission(Manifest.permission.WRITE_CALENDAR)) {
            throw SecurityException("Permission WRITE_CALENDAR refusée. Autorisez le calendrier dans Vault.")
        }
    }

    private fun listCalendars(): List<Map<String, Any?>> {
        ensureCalendarPermission(write = false)
        val projection = arrayOf(
            CalendarContract.Calendars._ID,
            CalendarContract.Calendars.NAME,
            CalendarContract.Calendars.CALENDAR_DISPLAY_NAME,
            CalendarContract.Calendars.ACCOUNT_NAME,
            CalendarContract.Calendars.IS_PRIMARY,
            CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL,
        )
        val out = mutableListOf<Map<String, Any?>>()
        context.contentResolver.query(
            CalendarContract.Calendars.CONTENT_URI,
            projection,
            null,
            null,
            "${CalendarContract.Calendars.IS_PRIMARY} DESC, ${CalendarContract.Calendars._ID} ASC",
        )?.use { cursor ->
            while (cursor.moveToNext()) {
                val access = cursor.getInt(5)
                out.add(
                    mapOf(
                        "id" to cursor.getLong(0),
                        "name" to (cursor.getString(1) ?: ""),
                        "displayName" to (cursor.getString(2) ?: ""),
                        "accountName" to (cursor.getString(3) ?: ""),
                        "isPrimary" to (cursor.getInt(4) == 1),
                        "writable" to (access >= CalendarContract.Calendars.CAL_ACCESS_CONTRIBUTOR),
                    ),
                )
            }
        }
        return out
    }

    private fun listCalendarEvents(
        startMs: Long,
        endMs: Long,
        limit: Int,
    ): List<Map<String, Any?>> {
        ensureCalendarPermission(write = false)
        val builder = CalendarContract.Instances.CONTENT_URI.buildUpon()
        ContentUris.appendId(builder, startMs)
        ContentUris.appendId(builder, endMs)
        val projection = arrayOf(
            CalendarContract.Instances.EVENT_ID,
            CalendarContract.Instances.CALENDAR_ID,
            CalendarContract.Instances.TITLE,
            CalendarContract.Instances.BEGIN,
            CalendarContract.Instances.END,
            CalendarContract.Instances.EVENT_LOCATION,
            CalendarContract.Instances.ALL_DAY,
            CalendarContract.Instances.DESCRIPTION,
        )
        val out = mutableListOf<Map<String, Any?>>()
        context.contentResolver.query(
            builder.build(),
            projection,
            null,
            null,
            "${CalendarContract.Instances.BEGIN} ASC",
        )?.use { cursor ->
            while (cursor.moveToNext() && out.size < limit) {
                out.add(
                    mapOf(
                        "eventId" to cursor.getLong(0),
                        "calendarId" to cursor.getLong(1),
                        "title" to (cursor.getString(2) ?: "(Sans titre)"),
                        "startMs" to cursor.getLong(3),
                        "endMs" to cursor.getLong(4),
                        "location" to (cursor.getString(5) ?: ""),
                        "allDay" to (cursor.getInt(6) == 1),
                        "description" to (cursor.getString(7) ?: ""),
                    ),
                )
            }
        }
        return out
    }

    private fun createCalendarEvent(
        calendarId: Long?,
        title: String,
        startMs: Long?,
        endMs: Long?,
        description: String,
        location: String,
        allDay: Boolean,
        reminderMinutes: Int?,
    ): Map<String, Any?> {
        ensureCalendarPermission(write = true)
        if (title.isEmpty()) {
            throw IllegalArgumentException("title est obligatoire.")
        }
        if (startMs == null) {
            throw IllegalArgumentException("start_iso ou start_ms est obligatoire.")
        }
        val effectiveEnd = endMs ?: (startMs + 60L * 60L * 1000L)

        var targetCalId = calendarId
        if (targetCalId == null) {
            val calendars = listCalendars()
            val writable = calendars.firstOrNull { (it["writable"] as? Boolean) == true }
                ?: calendars.firstOrNull()
                ?: throw IllegalStateException("Aucun agenda trouvé sur le téléphone.")
            targetCalId = (writable["id"] as Number).toLong()
        }

        val values = ContentValues().apply {
            put(CalendarContract.Events.CALENDAR_ID, targetCalId)
            put(CalendarContract.Events.TITLE, title)
            put(CalendarContract.Events.DTSTART, startMs)
            put(CalendarContract.Events.DTEND, effectiveEnd)
            put(CalendarContract.Events.EVENT_TIMEZONE, TimeZone.getDefault().id)
            put(CalendarContract.Events.ALL_DAY, if (allDay) 1 else 0)
            if (description.isNotEmpty()) put(CalendarContract.Events.DESCRIPTION, description)
            if (location.isNotEmpty()) put(CalendarContract.Events.EVENT_LOCATION, location)
        }

        val uri = context.contentResolver.insert(CalendarContract.Events.CONTENT_URI, values)
            ?: throw IllegalStateException("Impossible d'insérer l'événement dans le calendrier.")
        val eventId = uri.lastPathSegment?.toLongOrNull()

        if (eventId != null && reminderMinutes != null && reminderMinutes >= 0) {
            val rem = ContentValues().apply {
                put(CalendarContract.Reminders.EVENT_ID, eventId)
                put(CalendarContract.Reminders.MINUTES, reminderMinutes)
                put(CalendarContract.Reminders.METHOD, CalendarContract.Reminders.METHOD_ALERT)
            }
            context.contentResolver.insert(CalendarContract.Reminders.CONTENT_URI, rem)
        }

        return mapOf(
            "status" to "created",
            "eventId" to eventId,
            "calendarId" to targetCalId,
            "title" to title,
            "startMs" to startMs,
            "endMs" to effectiveEnd,
        )
    }
}
