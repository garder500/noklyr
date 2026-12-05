package com.noklyr.noklyr

import android.Manifest
import android.annotation.SuppressLint
import android.app.ActivityManager
import android.app.role.RoleManager
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.ContentProviderOperation
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.location.Address
import android.location.Geocoder
import android.location.Location
import android.location.LocationManager
import android.media.AudioManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.CancellationSignal
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.provider.AlarmClock
import android.provider.CalendarContract
import android.provider.ContactsContract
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
import kotlin.coroutines.resume
import kotlin.math.roundToInt
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Play-Store-compliant Native Local Phone Harness exposing:
 * - System/security/network audit (without QUERY_ALL_PACKAGES)
 * - Scoped SAF multi-folder storage access (ACTION_OPEN_DOCUMENT_TREE)
 * - Android Calendar CRUD/search & ContactsContract search/upsert
 * - Foreground Location + Geocoder, System Intents/Torch/Volume/Clipboard
 * - ML Kit On-Device Vision (OCR, QR scan/generate, Entity extraction)
 * - Per-domain modular user preferences stored in SharedPreferences
 */
class DeviceHarnessBridge(
    private val context: Context,
    private val scope: CoroutineScope,
    private val mlKitBridge: MlKitNativeBridge? = null,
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

            "searchCalendarEvents" -> {
                val now = System.currentTimeMillis()
                val query = call.argument<String>("query") ?: ""
                val startMs = call.argument<Number>("startMs")?.toLong()
                    ?: (now - 30L * 24L * 60L * 60L * 1000L)
                val endMs = call.argument<Number>("endMs")?.toLong()
                    ?: (now + 90L * 24L * 60L * 60L * 1000L)
                val limit = (call.argument<Int>("limit") ?: 40).coerceIn(1, 200)
                runIo(result) { searchCalendarEvents(query, startMs, endMs, limit) }
            }

            "updateCalendarEvent" -> {
                val eventId = call.argument<Number>("eventId")?.toLong()
                val title = call.argument<String>("title")
                val startMs = call.argument<Number>("startMs")?.toLong()
                val endMs = call.argument<Number>("endMs")?.toLong()
                val description = call.argument<String>("description")
                val location = call.argument<String>("location")
                runIo(result) {
                    updateCalendarEvent(
                        eventId = eventId,
                        title = title,
                        startMs = startMs,
                        endMs = endMs,
                        description = description,
                        location = location,
                    )
                }
            }

            "deleteCalendarEvent" -> {
                val eventId = call.argument<Number>("eventId")?.toLong()
                runIo(result) { deleteCalendarEvent(eventId) }
            }

            "searchContacts" -> {
                val query = call.argument<String>("query") ?: ""
                val limit = (call.argument<Int>("limit") ?: 25).coerceIn(1, 100)
                runIo(result) { searchContacts(query, limit) }
            }

            "upsertContact" -> {
                val contactId = call.argument<Number>("contactId")?.toLong()
                val displayName = call.argument<String>("displayName")?.trim() ?: ""
                val phone = call.argument<String>("phone")?.trim()
                val email = call.argument<String>("email")?.trim()
                val organization = call.argument<String>("organization")?.trim()
                val note = call.argument<String>("note")?.trim()
                runIo(result) {
                    upsertContact(
                        contactId = contactId,
                        displayName = displayName,
                        phone = phone,
                        email = email,
                        organization = organization,
                        note = note,
                    )
                }
            }

            "getCurrentLocation" -> runSuspendIo(result) { getCurrentLocation() }

            "readClipboard" -> runSuspendIo(result) { readClipboard() }

            "writeClipboard" -> {
                val text = call.argument<String>("text") ?: ""
                runSuspendIo(result) { writeClipboard(text) }
            }

            "setAlarm" -> {
                val hour = call.argument<Number>("hour")?.toInt() ?: -1
                val minutes = call.argument<Number>("minutes")?.toInt() ?: -1
                val message = call.argument<String>("message") ?: "Alarme Noklyr"
                val days = call.argument<List<Number>>("days")?.map { it.toInt() }
                runIo(result) { setAlarm(hour, minutes, message, days) }
            }

            "setTimer" -> {
                val seconds = call.argument<Number>("seconds")?.toInt() ?: 0
                val message = call.argument<String>("message") ?: "Minuteur Noklyr"
                runIo(result) { setTimer(seconds, message) }
            }

            "setFlashlight" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                runIo(result) { setFlashlight(enabled) }
            }

            "setVolume" -> {
                val stream = call.argument<String>("stream")?.trim()?.lowercase() ?: "media"
                val percent = (call.argument<Number>("percent")?.toInt() ?: 50).coerceIn(0, 100)
                runIo(result) { setVolume(stream, percent) }
            }

            "openAction" -> {
                val kind = call.argument<String>("kind")?.trim()?.lowercase() ?: ""
                val target = call.argument<String>("target")?.trim() ?: ""
                val subject = call.argument<String>("subject") ?: ""
                val body = call.argument<String>("body") ?: ""
                runIo(result) { openAction(kind, target, subject, body) }
            }

            "visionOcr" -> {
                val path = call.argument<String>("path") ?: ""
                val script = call.argument<String>("script") ?: "latin"
                runSuspendIo(result) { visionOcr(path, script) }
            }

            "visionScanQr" -> {
                val path = call.argument<String>("path") ?: ""
                runSuspendIo(result) { visionScanQr(path) }
            }

            "visionExtractEntities" -> {
                val text = call.argument<String>("text") ?: ""
                runSuspendIo(result) { visionExtractEntities(text) }
            }

            "visionGenerateQr" -> {
                val content = call.argument<String>("content") ?: ""
                val size = (call.argument<Number>("size")?.toInt() ?: 512).coerceIn(128, 1024)
                val outputPath = call.argument<String>("outputPath")
                runIo(result) { visionGenerateQr(content, size, outputPath) }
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

    private fun runSuspendIo(result: MethodChannel.Result, block: suspend () -> Any?) {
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
        val isDefaultAssistant = readDefaultAssistantState()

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

    /**
     * Vrai si Noklyr détient réellement le rôle d'assistant par défaut.
     *
     * API 29+ : RoleManager est la source de vérité (Settings.Secure "assistant"
     * peut contenir n'importe quelle valeur, y compris une simple mention du
     * package). En dessous, on compare le composant aplati du
     * VoiceInteractionService à la valeur système au lieu d'un contains() naïf.
     */
    private fun readDefaultAssistantState(): Boolean {
        if (Build.VERSION.SDK_INT >= 29) {
            return try {
                val roleManager = context.getSystemService(RoleManager::class.java)
                roleManager?.isRoleHeld(RoleManager.ROLE_ASSISTANT) == true
            } catch (_: Exception) {
                false
            }
        }
        val expected = ComponentName(
            context,
            NoklyrVoiceInteractionService::class.java,
        ).flattenToString()
        val expectedShort = ComponentName(
            context,
            NoklyrVoiceInteractionService::class.java,
        ).flattenToShortString()
        val resolver = context.contentResolver
        val assistantSetting = Settings.Secure.getString(resolver, "assistant") ?: ""
        val voiceServiceSetting =
            Settings.Secure.getString(resolver, "voice_interaction_service") ?: ""
        fun matches(value: String): Boolean =
            value.isNotEmpty() && (value == expected || value == expectedShort)
        return matches(assistantSetting) || matches(voiceServiceSetting)
    }

    private fun hasPermission(permission: String): Boolean =
        ContextCompat.checkSelfPermission(context, permission) == PackageManager.PERMISSION_GRANTED

    /**
     * Demande le rôle ROLE_ASSISTANT (API 29+) ; repli sur les écrans de
     * réglages vocaux/par défaut si le rôle n'est pas disponible.
     */
    private fun openDefaultAssistantSettings() {
        if (Build.VERSION.SDK_INT >= 29) {
            try {
                val roleManager = context.getSystemService(RoleManager::class.java)
                if (roleManager != null && roleManager.isRoleAvailable(RoleManager.ROLE_ASSISTANT)) {
                    val request = roleManager.createRequestRoleIntent(RoleManager.ROLE_ASSISTANT)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    context.startActivity(request)
                    return
                }
            } catch (_: Exception) {
                // On retombe sur les écrans de réglages ci-dessous.
            }
        }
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

    private fun searchCalendarEvents(
        query: String,
        startMs: Long,
        endMs: Long,
        limit: Int,
    ): List<Map<String, Any?>> {
        val all = listCalendarEvents(startMs, endMs, 500)
        val q = query.trim().lowercase()
        if (q.isEmpty()) return all.take(limit)
        return all.filter { ev ->
            val title = (ev["title"] as? String).orEmpty().lowercase()
            val desc = (ev["description"] as? String).orEmpty().lowercase()
            val loc = (ev["location"] as? String).orEmpty().lowercase()
            title.contains(q) || desc.contains(q) || loc.contains(q)
        }.take(limit)
    }

    private fun updateCalendarEvent(
        eventId: Long?,
        title: String?,
        startMs: Long?,
        endMs: Long?,
        description: String?,
        location: String?,
    ): Map<String, Any?> {
        ensureCalendarPermission(write = true)
        if (eventId == null || eventId <= 0L) {
            throw IllegalArgumentException("event_id valide obligatoire.")
        }
        val values = ContentValues()
        if (!title.isNullOrBlank()) values.put(CalendarContract.Events.TITLE, title.trim())
        if (startMs != null) values.put(CalendarContract.Events.DTSTART, startMs)
        if (endMs != null) values.put(CalendarContract.Events.DTEND, endMs)
        if (description != null) values.put(CalendarContract.Events.DESCRIPTION, description)
        if (location != null) values.put(CalendarContract.Events.EVENT_LOCATION, location)
        if (values.size() == 0) {
            throw IllegalArgumentException("Aucun champ à mettre à jour fourni.")
        }
        val uri = ContentUris.withAppendedId(CalendarContract.Events.CONTENT_URI, eventId)
        val rows = context.contentResolver.update(uri, values, null, null)
        return mapOf(
            "status" to if (rows > 0) "updated" else "not_found",
            "eventId" to eventId,
            "updatedRows" to rows,
        )
    }

    private fun deleteCalendarEvent(eventId: Long?): Map<String, Any?> {
        ensureCalendarPermission(write = true)
        if (eventId == null || eventId <= 0L) {
            throw IllegalArgumentException("event_id valide obligatoire.")
        }
        val uri = ContentUris.withAppendedId(CalendarContract.Events.CONTENT_URI, eventId)
        val rows = context.contentResolver.delete(uri, null, null)
        return mapOf(
            "status" to if (rows > 0) "deleted" else "not_found",
            "eventId" to eventId,
            "deletedRows" to rows,
        )
    }

    // -------------------------------------------------------------------------
    // Android Contacts (ContactsContract)
    // -------------------------------------------------------------------------

    private fun ensureContactsPermission(write: Boolean) {
        if (!hasPermission(Manifest.permission.READ_CONTACTS)) {
            throw SecurityException("Permission READ_CONTACTS refusée. Autorisez Contacts dans Vault.")
        }
        if (write && !hasPermission(Manifest.permission.WRITE_CONTACTS)) {
            throw SecurityException("Permission WRITE_CONTACTS refusée. Autorisez Contacts dans Vault.")
        }
    }

    private data class ContactBucket(
        val contactId: Long,
        var displayName: String = "",
        val phones: LinkedHashSet<String> = linkedSetOf(),
        val emails: LinkedHashSet<String> = linkedSetOf(),
        var organization: String = "",
        var note: String = "",
    )

    private fun searchContacts(query: String, limit: Int): List<Map<String, Any?>> {
        ensureContactsPermission(write = false)
        val q = query.trim().lowercase()
        val resolver = context.contentResolver
        val buckets = LinkedHashMap<Long, ContactBucket>()

        val projection = arrayOf(
            ContactsContract.Data.CONTACT_ID,
            ContactsContract.Data.DISPLAY_NAME_PRIMARY,
            ContactsContract.Data.MIMETYPE,
            ContactsContract.Data.DATA1,
            ContactsContract.Data.DATA4,
        )
        val selection = "${ContactsContract.Data.MIMETYPE} IN (?, ?, ?, ?)"
        val selectionArgs = arrayOf(
            ContactsContract.CommonDataKinds.Phone.CONTENT_ITEM_TYPE,
            ContactsContract.CommonDataKinds.Email.CONTENT_ITEM_TYPE,
            ContactsContract.CommonDataKinds.Organization.CONTENT_ITEM_TYPE,
            ContactsContract.CommonDataKinds.Note.CONTENT_ITEM_TYPE,
        )

        resolver.query(
            ContactsContract.Data.CONTENT_URI,
            projection,
            selection,
            selectionArgs,
            "${ContactsContract.Data.DISPLAY_NAME_PRIMARY} ASC",
        )?.use { c ->
            while (c.moveToNext()) {
                val id = c.getLong(0)
                val name = c.getString(1) ?: ""
                val mime = c.getString(2) ?: ""
                val data1 = c.getString(3)?.trim() ?: ""
                val bucket = buckets.getOrPut(id) { ContactBucket(id, name) }
                if (bucket.displayName.isEmpty() && name.isNotEmpty()) {
                    bucket.displayName = name
                }
                when (mime) {
                    ContactsContract.CommonDataKinds.Phone.CONTENT_ITEM_TYPE ->
                        if (data1.isNotEmpty()) bucket.phones.add(data1)
                    ContactsContract.CommonDataKinds.Email.CONTENT_ITEM_TYPE ->
                        if (data1.isNotEmpty()) bucket.emails.add(data1)
                    ContactsContract.CommonDataKinds.Organization.CONTENT_ITEM_TYPE ->
                        if (data1.isNotEmpty() && bucket.organization.isEmpty()) {
                            bucket.organization = data1
                        }
                    ContactsContract.CommonDataKinds.Note.CONTENT_ITEM_TYPE ->
                        if (data1.isNotEmpty() && bucket.note.isEmpty()) {
                            bucket.note = data1
                        }
                }
            }
        }

        // Fallback lookup for name-only contacts with no phone/email/org/note rows.
        if (buckets.size < limit) {
            resolver.query(
                ContactsContract.Contacts.CONTENT_URI,
                arrayOf(ContactsContract.Contacts._ID, ContactsContract.Contacts.DISPLAY_NAME_PRIMARY),
                null,
                null,
                "${ContactsContract.Contacts.DISPLAY_NAME_PRIMARY} ASC",
            )?.use { c ->
                while (c.moveToNext()) {
                    val id = c.getLong(0)
                    val name = c.getString(1) ?: ""
                    buckets.putIfAbsent(id, ContactBucket(id, name))
                }
            }
        }

        val filtered = if (q.isEmpty()) {
            buckets.values.toList()
        } else {
            buckets.values.filter { b ->
                b.displayName.lowercase().contains(q) ||
                    b.organization.lowercase().contains(q) ||
                    b.phones.any { it.lowercase().contains(q) } ||
                    b.emails.any { it.lowercase().contains(q) } ||
                    b.note.lowercase().contains(q)
            }
        }

        return filtered.take(limit).map { b ->
            mapOf(
                "contactId" to b.contactId,
                "displayName" to b.displayName,
                "phones" to b.phones.toList(),
                "emails" to b.emails.toList(),
                "organization" to b.organization,
                "note" to b.note,
            )
        }
    }

    private fun upsertContact(
        contactId: Long?,
        displayName: String,
        phone: String?,
        email: String?,
        organization: String?,
        note: String?,
    ): Map<String, Any?> {
        ensureContactsPermission(write = true)
        val resolver = context.contentResolver
        val ops = ArrayList<ContentProviderOperation>()

        if (contactId != null && contactId > 0L) {
            var rawContactId: Long? = null
            resolver.query(
                ContactsContract.RawContacts.CONTENT_URI,
                arrayOf(ContactsContract.RawContacts._ID),
                "${ContactsContract.RawContacts.CONTACT_ID} = ? AND ${ContactsContract.RawContacts.DELETED} = 0",
                arrayOf(contactId.toString()),
                null,
            )?.use { c ->
                if (c.moveToFirst()) rawContactId = c.getLong(0)
            }
            val rawId = rawContactId ?: throw IllegalArgumentException("Contact introuvable : $contactId")

            if (displayName.isNotEmpty()) {
                ops.add(
                    ContentProviderOperation.newUpdate(ContactsContract.Data.CONTENT_URI)
                        .withSelection(
                            "${ContactsContract.Data.RAW_CONTACT_ID} = ? AND ${ContactsContract.Data.MIMETYPE} = ?",
                            arrayOf(
                                rawId.toString(),
                                ContactsContract.CommonDataKinds.StructuredName.CONTENT_ITEM_TYPE,
                            ),
                        )
                        .withValue(
                            ContactsContract.CommonDataKinds.StructuredName.DISPLAY_NAME,
                            displayName,
                        )
                        .build(),
                )
            }
            if (!phone.isNullOrEmpty()) {
                ops.add(
                    ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                        .withValue(ContactsContract.Data.RAW_CONTACT_ID, rawId)
                        .withValue(
                            ContactsContract.Data.MIMETYPE,
                            ContactsContract.CommonDataKinds.Phone.CONTENT_ITEM_TYPE,
                        )
                        .withValue(ContactsContract.CommonDataKinds.Phone.NUMBER, phone)
                        .withValue(
                            ContactsContract.CommonDataKinds.Phone.TYPE,
                            ContactsContract.CommonDataKinds.Phone.TYPE_MOBILE,
                        )
                        .build(),
                )
            }
            if (!email.isNullOrEmpty()) {
                ops.add(
                    ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                        .withValue(ContactsContract.Data.RAW_CONTACT_ID, rawId)
                        .withValue(
                            ContactsContract.Data.MIMETYPE,
                            ContactsContract.CommonDataKinds.Email.CONTENT_ITEM_TYPE,
                        )
                        .withValue(ContactsContract.CommonDataKinds.Email.ADDRESS, email)
                        .withValue(
                            ContactsContract.CommonDataKinds.Email.TYPE,
                            ContactsContract.CommonDataKinds.Email.TYPE_WORK,
                        )
                        .build(),
                )
            }
            if (!organization.isNullOrEmpty()) {
                ops.add(
                    ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                        .withValue(ContactsContract.Data.RAW_CONTACT_ID, rawId)
                        .withValue(
                            ContactsContract.Data.MIMETYPE,
                            ContactsContract.CommonDataKinds.Organization.CONTENT_ITEM_TYPE,
                        )
                        .withValue(ContactsContract.CommonDataKinds.Organization.COMPANY, organization)
                        .build(),
                )
            }
            if (!note.isNullOrEmpty()) {
                ops.add(
                    ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                        .withValue(ContactsContract.Data.RAW_CONTACT_ID, rawId)
                        .withValue(
                            ContactsContract.Data.MIMETYPE,
                            ContactsContract.CommonDataKinds.Note.CONTENT_ITEM_TYPE,
                        )
                        .withValue(ContactsContract.CommonDataKinds.Note.NOTE, note)
                        .build(),
                )
            }
            if (ops.isEmpty()) {
                throw IllegalArgumentException("Aucun champ à mettre à jour fourni.")
            }
            resolver.applyBatch(ContactsContract.AUTHORITY, ops)
            return mapOf(
                "status" to "updated",
                "contactId" to contactId,
                "rawContactId" to rawId,
                "displayName" to displayName,
            )
        }

        if (displayName.isEmpty()) {
            throw IllegalArgumentException("display_name est obligatoire pour créer un contact.")
        }
        ops.add(
            ContentProviderOperation.newInsert(ContactsContract.RawContacts.CONTENT_URI)
                .withValue(ContactsContract.RawContacts.ACCOUNT_TYPE, null)
                .withValue(ContactsContract.RawContacts.ACCOUNT_NAME, null)
                .build(),
        )
        ops.add(
            ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                .withValueBackReference(ContactsContract.Data.RAW_CONTACT_ID, 0)
                .withValue(
                    ContactsContract.Data.MIMETYPE,
                    ContactsContract.CommonDataKinds.StructuredName.CONTENT_ITEM_TYPE,
                )
                .withValue(ContactsContract.CommonDataKinds.StructuredName.DISPLAY_NAME, displayName)
                .build(),
        )
        if (!phone.isNullOrEmpty()) {
            ops.add(
                ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                    .withValueBackReference(ContactsContract.Data.RAW_CONTACT_ID, 0)
                    .withValue(
                        ContactsContract.Data.MIMETYPE,
                        ContactsContract.CommonDataKinds.Phone.CONTENT_ITEM_TYPE,
                    )
                    .withValue(ContactsContract.CommonDataKinds.Phone.NUMBER, phone)
                    .withValue(
                        ContactsContract.CommonDataKinds.Phone.TYPE,
                        ContactsContract.CommonDataKinds.Phone.TYPE_MOBILE,
                    )
                    .build(),
            )
        }
        if (!email.isNullOrEmpty()) {
            ops.add(
                ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                    .withValueBackReference(ContactsContract.Data.RAW_CONTACT_ID, 0)
                    .withValue(
                        ContactsContract.Data.MIMETYPE,
                        ContactsContract.CommonDataKinds.Email.CONTENT_ITEM_TYPE,
                    )
                    .withValue(ContactsContract.CommonDataKinds.Email.ADDRESS, email)
                    .withValue(
                        ContactsContract.CommonDataKinds.Email.TYPE,
                        ContactsContract.CommonDataKinds.Email.TYPE_WORK,
                    )
                    .build(),
            )
        }
        if (!organization.isNullOrEmpty()) {
            ops.add(
                ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                    .withValueBackReference(ContactsContract.Data.RAW_CONTACT_ID, 0)
                    .withValue(
                        ContactsContract.Data.MIMETYPE,
                        ContactsContract.CommonDataKinds.Organization.CONTENT_ITEM_TYPE,
                    )
                    .withValue(ContactsContract.CommonDataKinds.Organization.COMPANY, organization)
                    .build(),
            )
        }
        if (!note.isNullOrEmpty()) {
            ops.add(
                ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                    .withValueBackReference(ContactsContract.Data.RAW_CONTACT_ID, 0)
                    .withValue(
                        ContactsContract.Data.MIMETYPE,
                        ContactsContract.CommonDataKinds.Note.CONTENT_ITEM_TYPE,
                    )
                    .withValue(ContactsContract.CommonDataKinds.Note.NOTE, note)
                    .build(),
            )
        }
        val batchRes = resolver.applyBatch(ContactsContract.AUTHORITY, ops)
        val rawId = batchRes.firstOrNull()?.uri?.lastPathSegment?.toLongOrNull()
        var createdContactId: Long? = null
        if (rawId != null) {
            resolver.query(
                ContactsContract.RawContacts.CONTENT_URI,
                arrayOf(ContactsContract.RawContacts.CONTACT_ID),
                "${ContactsContract.RawContacts._ID} = ?",
                arrayOf(rawId.toString()),
                null,
            )?.use { c ->
                if (c.moveToFirst()) createdContactId = c.getLong(0)
            }
        }
        return mapOf(
            "status" to "created",
            "contactId" to createdContactId,
            "rawContactId" to rawId,
            "displayName" to displayName,
        )
    }

    // -------------------------------------------------------------------------
    // Foreground Location + Reverse Geocoding
    // -------------------------------------------------------------------------

    @SuppressLint("MissingPermission")
    private suspend fun getCurrentLocation(): Map<String, Any?> {
        val hasLoc = hasPermission(Manifest.permission.ACCESS_FINE_LOCATION) ||
            hasPermission(Manifest.permission.ACCESS_COARSE_LOCATION)
        if (!hasLoc) {
            throw SecurityException(
                "Permission Localisation refusée. Autorisez Localisation GPS dans Vault.",
            )
        }
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val providers = buildList {
            if (Build.VERSION.SDK_INT >= 31) add(LocationManager.FUSED_PROVIDER)
            add(LocationManager.GPS_PROVIDER)
            add(LocationManager.NETWORK_PROVIDER)
            add(LocationManager.PASSIVE_PROVIDER)
        }

        var best: Location? = null
        if (Build.VERSION.SDK_INT >= 30) {
            for (provider in providers) {
                val enabled = try {
                    lm.isProviderEnabled(provider)
                } catch (_: Exception) {
                    false
                }
                if (!enabled) continue
                val fix = withTimeoutOrNull(4500L) {
                    suspendCancellableCoroutine<Location?> { cont ->
                        val signal = CancellationSignal()
                        cont.invokeOnCancellation { signal.cancel() }
                        try {
                            lm.getCurrentLocation(
                                provider,
                                signal,
                                ContextCompat.getMainExecutor(context),
                            ) { loc ->
                                if (cont.isActive) cont.resume(loc)
                            }
                        } catch (_: Exception) {
                            if (cont.isActive) cont.resume(null)
                        }
                    }
                }
                if (fix != null) {
                    best = fix
                    break
                }
            }
        }

        if (best == null) {
            for (provider in providers) {
                val loc = try {
                    lm.getLastKnownLocation(provider)
                } catch (_: Exception) {
                    null
                }
                if (loc != null && (best == null || loc.accuracy < best.accuracy)) {
                    best = loc
                }
            }
        }

        val resolved = best ?: throw IllegalStateException(
            "Position indisponible (activez le GPS et réessayez).",
        )

        var addressLine = ""
        var city = ""
        var postalCode = ""
        var country = ""
        if (Geocoder.isPresent()) {
            val geocoder = Geocoder(context, Locale.getDefault())
            val addr: Address? = if (Build.VERSION.SDK_INT >= 33) {
                withTimeoutOrNull(4000L) {
                    suspendCancellableCoroutine { cont ->
                        try {
                            geocoder.getFromLocation(
                                resolved.latitude,
                                resolved.longitude,
                                1,
                                object : Geocoder.GeocodeListener {
                                    override fun onGeocode(addresses: MutableList<Address>) {
                                        if (cont.isActive) cont.resume(addresses.firstOrNull())
                                    }

                                    override fun onError(errorMessage: String?) {
                                        if (cont.isActive) cont.resume(null)
                                    }
                                },
                            )
                        } catch (_: Exception) {
                            if (cont.isActive) cont.resume(null)
                        }
                    }
                }
            } else {
                try {
                    @Suppress("DEPRECATION")
                    geocoder.getFromLocation(resolved.latitude, resolved.longitude, 1)?.firstOrNull()
                } catch (_: Exception) {
                    null
                }
            }
            if (addr != null) {
                addressLine = addr.getAddressLine(0) ?: ""
                city = addr.locality ?: addr.subAdminArea ?: ""
                postalCode = addr.postalCode ?: ""
                country = addr.countryName ?: ""
            }
        }

        return mapOf(
            "lat" to resolved.latitude,
            "lng" to resolved.longitude,
            "accuracyMeters" to resolved.accuracy.toDouble(),
            "timestampMs" to resolved.time,
            "provider" to (resolved.provider ?: ""),
            "addressLine" to addressLine,
            "city" to city,
            "postalCode" to postalCode,
            "country" to country,
        )
    }

    // -------------------------------------------------------------------------
    // System Actions & Intents
    // -------------------------------------------------------------------------

    private suspend fun readClipboard(): Map<String, Any?> = withContext(Dispatchers.Main) {
        val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        val text = cm?.primaryClip
            ?.takeIf { it.itemCount > 0 }
            ?.getItemAt(0)
            ?.coerceToText(context)
            ?.toString()
            .orEmpty()
        mapOf(
            "text" to text,
            "hasText" to text.isNotEmpty(),
        )
    }

    private suspend fun writeClipboard(text: String): Map<String, Any?> =
        withContext(Dispatchers.Main) {
            val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                ?: throw IllegalStateException("ClipboardManager indisponible.")
            cm.setPrimaryClip(ClipData.newPlainText("Noklyr", text))
            mapOf(
                "status" to "copied",
                "length" to text.length,
            )
        }

    private fun setAlarm(
        hour: Int,
        minutes: Int,
        message: String,
        days: List<Int>?,
    ): Map<String, Any?> {
        if (hour !in 0..23 || minutes !in 0..59) {
            throw IllegalArgumentException("hour (0-23) et minutes (0-59) invalides.")
        }
        val intent = Intent(AlarmClock.ACTION_SET_ALARM).apply {
            putExtra(AlarmClock.EXTRA_HOUR, hour)
            putExtra(AlarmClock.EXTRA_MINUTES, minutes)
            if (message.isNotBlank()) putExtra(AlarmClock.EXTRA_MESSAGE, message)
            if (!days.isNullOrEmpty()) {
                putIntegerArrayListExtra(AlarmClock.EXTRA_DAYS, ArrayList(days))
            }
            putExtra(AlarmClock.EXTRA_SKIP_UI, false)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        try {
            context.startActivity(intent)
        } catch (_: ActivityNotFoundException) {
            throw IllegalStateException("Aucune application Horloge trouvée pour régler l'alarme.")
        }
        return mapOf(
            "status" to "launched",
            "hour" to hour,
            "minutes" to minutes,
            "message" to message,
        )
    }

    private fun setTimer(seconds: Int, message: String): Map<String, Any?> {
        if (seconds <= 0) {
            throw IllegalArgumentException("seconds doit être > 0.")
        }
        val intent = Intent(AlarmClock.ACTION_SET_TIMER).apply {
            putExtra(AlarmClock.EXTRA_LENGTH, seconds)
            if (message.isNotBlank()) putExtra(AlarmClock.EXTRA_MESSAGE, message)
            putExtra(AlarmClock.EXTRA_SKIP_UI, false)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        try {
            context.startActivity(intent)
        } catch (_: ActivityNotFoundException) {
            throw IllegalStateException("Aucune application Horloge trouvée pour le minuteur.")
        }
        return mapOf(
            "status" to "launched",
            "seconds" to seconds,
            "message" to message,
        )
    }

    private fun setFlashlight(enabled: Boolean): Map<String, Any?> {
        val cm = context.getSystemService(Context.CAMERA_SERVICE) as? CameraManager
            ?: throw IllegalStateException("CameraManager indisponible.")
        val targetId = cm.cameraIdList.firstOrNull { id ->
            val chars = cm.getCameraCharacteristics(id)
            val hasFlash = chars.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
            val back = chars.get(CameraCharacteristics.LENS_FACING) == CameraCharacteristics.LENS_FACING_BACK
            hasFlash && back
        } ?: cm.cameraIdList.firstOrNull { id ->
            cm.getCameraCharacteristics(id).get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
        } ?: throw IllegalStateException("Aucun flash détecté sur cet appareil.")
        cm.setTorchMode(targetId, enabled)
        return mapOf(
            "status" to "ok",
            "enabled" to enabled,
            "cameraId" to targetId,
        )
    }

    private fun setVolume(stream: String, percent: Int): Map<String, Any?> {
        val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            ?: throw IllegalStateException("AudioManager indisponible.")
        val streamType = when (stream) {
            "media", "music" -> AudioManager.STREAM_MUSIC
            "ring" -> AudioManager.STREAM_RING
            "alarm" -> AudioManager.STREAM_ALARM
            "notification" -> AudioManager.STREAM_NOTIFICATION
            else -> throw IllegalArgumentException(
                "Flux inconnu : $stream (attendu : media, ring, alarm, notification)",
            )
        }
        val max = am.getStreamMaxVolume(streamType).coerceAtLeast(1)
        val clampedPct = percent.coerceIn(0, 100)
        val target = ((max * clampedPct) / 100.0).roundToInt().coerceIn(0, max)
        am.setStreamVolume(streamType, target, AudioManager.FLAG_SHOW_UI)
        return mapOf(
            "status" to "ok",
            "stream" to stream,
            "percent" to clampedPct,
            "index" to target,
            "maxIndex" to max,
        )
    }

    private fun openAction(
        kind: String,
        target: String,
        subject: String,
        body: String,
    ): Map<String, Any?> {
        if (target.isEmpty()) {
            throw IllegalArgumentException("target est obligatoire.")
        }
        val intent = when (kind) {
            "url" -> {
                val uri = Uri.parse(target)
                val scheme = uri.scheme?.lowercase() ?: ""
                if (scheme != "http" && scheme != "https") {
                    throw IllegalArgumentException("Seuls les liens http:// ou https:// sont autorisés.")
                }
                Intent(Intent.ACTION_VIEW, uri)
            }

            "maps" -> Intent(Intent.ACTION_VIEW, Uri.parse("geo:0,0?q=${Uri.encode(target)}"))

            "dial" -> Intent(Intent.ACTION_DIAL, Uri.parse("tel:${Uri.encode(target)}"))

            "sms" -> Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:${Uri.encode(target)}")).apply {
                if (body.isNotEmpty()) putExtra("sms_body", body)
            }

            "email" -> Intent(Intent.ACTION_SENDTO, Uri.parse("mailto:${Uri.encode(target)}")).apply {
                if (subject.isNotEmpty()) putExtra(Intent.EXTRA_SUBJECT, subject)
                if (body.isNotEmpty()) putExtra(Intent.EXTRA_TEXT, body)
            }

            "whatsapp" -> {
                val digits = target.replace(Regex("[^0-9]"), "")
                if (digits.isEmpty()) {
                    throw IllegalArgumentException("Numéro WhatsApp invalide.")
                }
                val encodedBody = if (body.isNotEmpty()) "?text=${Uri.encode(body)}" else ""
                Intent(Intent.ACTION_VIEW, Uri.parse("https://wa.me/$digits$encodedBody"))
            }

            else -> throw IllegalArgumentException(
                "Type d'action inconnu : $kind (url, maps, dial, sms, email, whatsapp)",
            )
        }
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            context.startActivity(intent)
        } catch (_: ActivityNotFoundException) {
            throw IllegalStateException("Aucune application trouvée pour ouvrir « $kind ».")
        }
        return mapOf(
            "status" to "opened",
            "kind" to kind,
            "target" to target,
        )
    }

    // -------------------------------------------------------------------------
    // On-Device Vision / OCR & QR (ML Kit)
    // -------------------------------------------------------------------------

    private suspend fun visionOcr(path: String, script: String): Map<String, Any?> {
        val bridge = mlKitBridge ?: throw IllegalStateException("Bridge ML Kit indisponible.")
        val (file, shouldDelete) = resolveFileToLocalTemp(path)
        return try {
            val out = bridge.ocrFromFile(file.absolutePath, script)
            val blocks = (out["blocks"] as? List<*>) ?: emptyList<Any?>()
            mapOf(
                "text" to (out["text"] ?: ""),
                "blocks" to blocks,
                "blockCount" to blocks.size,
                "imageWidth" to out["imageWidth"],
                "imageHeight" to out["imageHeight"],
            )
        } finally {
            if (shouldDelete) file.delete()
        }
    }

    private suspend fun visionScanQr(path: String): List<Map<String, Any?>> {
        val bridge = mlKitBridge ?: throw IllegalStateException("Bridge ML Kit indisponible.")
        val (file, shouldDelete) = resolveFileToLocalTemp(path)
        return try {
            bridge.scanBarcodeFromFile(file.absolutePath)
        } finally {
            if (shouldDelete) file.delete()
        }
    }

    private suspend fun visionExtractEntities(text: String): List<Map<String, Any?>> {
        val bridge = mlKitBridge ?: throw IllegalStateException("Bridge ML Kit indisponible.")
        if (text.isBlank()) return emptyList()
        return bridge.extractEntities(text)
    }

    private fun visionGenerateQr(
        content: String,
        size: Int,
        outputPath: String?,
    ): Map<String, Any?> {
        val bridge = mlKitBridge ?: throw IllegalStateException("Bridge ML Kit indisponible.")
        if (content.isBlank()) {
            throw IllegalArgumentException("content est obligatoire.")
        }
        val png = bridge.generateQrPng(content, size)
        return writeBytesToSafOrCache(
            outputPath = outputPath,
            defaultFileName = "qr_${System.currentTimeMillis()}.png",
            mimeType = "image/png",
            bytes = png,
        )
    }
}
