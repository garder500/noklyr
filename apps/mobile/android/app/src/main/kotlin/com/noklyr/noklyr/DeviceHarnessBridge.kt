package com.noklyr.noklyr

import android.Manifest
import android.app.ActivityManager
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ApplicationInfo
import android.content.pm.PackageInfo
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
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.TimeZone
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

/**
 * Native Local Phone Harness exposing device security/health audit,
 * installed apps inventory, scoped user storage file inspection, and Android
 * CalendarContract read/write operations to the Noklyr AI agent.
 */
class DeviceHarnessBridge(
    private val context: Context,
    private val scope: CoroutineScope,
) {
    private val mainHandler = Handler(Looper.getMainLooper())

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getPermissionsStatus" -> {
                result.success(getPermissionsStatus())
            }

            "requestStorageAllFiles" -> {
                openAllFilesSettings()
                result.success(true)
            }

            "openDefaultAssistantSettings" -> {
                openDefaultAssistantSettings()
                result.success(true)
            }

            "getDeviceAudit" -> runIo(result) { getDeviceAudit() }

            "listInstalledApps" -> {
                val includeSystem = call.argument<Boolean>("includeSystem") ?: false
                val query = call.argument<String>("query") ?: ""
                val limit = (call.argument<Int>("limit") ?: 60).coerceIn(1, 300)
                runIo(result) { listInstalledApps(includeSystem, query, limit) }
            }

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

    fun getPermissionsStatus(): Map<String, Any?> {
        val storageAllFiles = hasAllFilesAccess()
        val calRead = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.READ_CALENDAR,
        ) == PackageManager.PERMISSION_GRANTED
        val calWrite = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.WRITE_CALENDAR,
        ) == PackageManager.PERMISSION_GRANTED
        val mic = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.RECORD_AUDIO,
        ) == PackageManager.PERMISSION_GRANTED
        val notifications = if (Build.VERSION.SDK_INT >= 33) {
            ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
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
            "storageAllFiles" to storageAllFiles,
            "calendarRead" to calRead,
            "calendarWrite" to calWrite,
            "microphone" to mic,
            "notifications" to notifications,
            "isDefaultAssistant" to isDefaultAssistant,
        )
    }

    private fun hasAllFilesAccess(): Boolean =
        if (Build.VERSION.SDK_INT >= 30) {
            Environment.isExternalStorageManager()
        } else {
            ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.READ_EXTERNAL_STORAGE,
            ) == PackageManager.PERMISSION_GRANTED
        }

    private fun openAllFilesSettings() {
        val pkgIntent = Intent(
            Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
            Uri.parse("package:${context.packageName}"),
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            context.startActivity(pkgIntent)
        } catch (_: Exception) {
            val fallback = Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(fallback)
        }
    }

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

    private fun getDeviceAudit(): Map<String, Any?> {
        val batteryIntent = context.registerReceiver(
            null,
            IntentFilter(Intent.ACTION_BATTERY_CHANGED),
        )
        val level = batteryIntent?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = batteryIntent?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
        val pct = if (level >= 0 && scale > 0) ((level * 100f) / scale).toInt() else -1
        val plugged = batteryIntent?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0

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

        val packages = installedPackagesWithPermissions()
        var userCount = 0
        var systemCount = 0
        val sensitiveUserApps = mutableListOf<Map<String, Any?>>()
        val pm = context.packageManager

        for (pkg in packages) {
            val appInfo = pkg.applicationInfo
            val isSystem = appInfo != null &&
                (appInfo.flags and ApplicationInfo.FLAG_SYSTEM) != 0
            if (isSystem) {
                systemCount++
                continue
            }
            userCount++
            val grantedSensitive = extractGrantedSensitivePermissions(pkg)
            if (grantedSensitive.isNotEmpty() && sensitiveUserApps.size < 25) {
                val label = appInfo?.let { pm.getApplicationLabel(it).toString() } ?: pkg.packageName
                sensitiveUserApps.add(
                    mapOf(
                        "packageName" to pkg.packageName,
                        "label" to label,
                        "permissions" to grantedSensitive,
                    ),
                )
            }
        }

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
            ),
            "memory" to mapOf(
                "totalMb" to (memInfo.totalMem / (1024L * 1024L)),
                "availMb" to (memInfo.availMem / (1024L * 1024L)),
                "lowMemory" to memInfo.lowMemory,
            ),
            "storage" to mapOf(
                "rootPath" to storageRoot.absolutePath,
                "totalGb" to String.format("%.1f", totalBytes / 1_073_741_824.0),
                "freeGb" to String.format("%.1f", availBytes / 1_073_741_824.0),
                "usedPercent" to usedPct,
                "allFilesGranted" to hasAllFilesAccess(),
            ),
            "network" to mapOf(
                "transports" to transports,
                "vpnActive" to vpnActive,
            ),
            "appsSummary" to mapOf(
                "totalCount" to packages.size,
                "userAppCount" to userCount,
                "systemAppCount" to systemCount,
                "sensitiveUserApps" to sensitiveUserApps,
            ),
        )
    }

    private fun listInstalledApps(
        includeSystem: Boolean,
        query: String,
        limit: Int,
    ): List<Map<String, Any?>> {
        val pm = context.packageManager
        val q = query.trim().lowercase()
        val packages = installedPackagesWithPermissions()
        val out = mutableListOf<Map<String, Any?>>()

        for (pkg in packages) {
            val appInfo = pkg.applicationInfo
            val isSystem = appInfo != null &&
                (appInfo.flags and ApplicationInfo.FLAG_SYSTEM) != 0
            if (!includeSystem && isSystem) continue
            val label = appInfo?.let { pm.getApplicationLabel(it).toString() } ?: pkg.packageName
            if (q.isNotEmpty() &&
                !label.lowercase().contains(q) &&
                !pkg.packageName.lowercase().contains(q)
            ) {
                continue
            }
            out.add(
                mapOf(
                    "packageName" to pkg.packageName,
                    "label" to label,
                    "versionName" to (pkg.versionName ?: ""),
                    "isSystem" to isSystem,
                    "firstInstallTime" to pkg.firstInstallTime,
                    "lastUpdateTime" to pkg.lastUpdateTime,
                    "grantedSensitivePermissions" to extractGrantedSensitivePermissions(pkg),
                ),
            )
            if (out.size >= limit) break
        }
        return out.sortedBy { (it["label"] as? String)?.lowercase() ?: "" }
    }

    private fun installedPackagesWithPermissions(): List<PackageInfo> {
        val pm = context.packageManager
        return if (Build.VERSION.SDK_INT >= 33) {
            pm.getInstalledPackages(
                PackageManager.PackageInfoFlags.of(PackageManager.GET_PERMISSIONS.toLong()),
            )
        } else {
            @Suppress("DEPRECATION")
            pm.getInstalledPackages(PackageManager.GET_PERMISSIONS)
        }
    }

    private fun extractGrantedSensitivePermissions(pkg: PackageInfo): List<String> {
        val perms = pkg.requestedPermissions ?: return emptyList()
        val flags = pkg.requestedPermissionsFlags ?: return emptyList()
        val out = mutableListOf<String>()
        val watch = setOf(
            Manifest.permission.CAMERA,
            Manifest.permission.RECORD_AUDIO,
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION,
            Manifest.permission.READ_CALENDAR,
            Manifest.permission.WRITE_CALENDAR,
            Manifest.permission.READ_CONTACTS,
            Manifest.permission.READ_SMS,
            Manifest.permission.READ_CALL_LOG,
            Manifest.permission.MANAGE_EXTERNAL_STORAGE,
            Manifest.permission.POST_NOTIFICATIONS,
        )
        for (i in perms.indices) {
            val name = perms[i]
            val granted = i < flags.size &&
                (flags[i] and PackageInfo.REQUESTED_PERMISSION_GRANTED) != 0
            if (granted && watch.contains(name)) {
                out.add(name.removePrefix("android.permission."))
            }
        }
        return out
    }

    private fun resolveStorageFile(rawPath: String): File {
        if (!hasAllFilesAccess()) {
            throw SecurityException(
                "Accès complet au stockage non accordé. Ouvrez Vault -> Phone Harness -> Stockage complet.",
            )
        }
        val root = Environment.getExternalStorageDirectory().canonicalFile
        val trimmed = rawPath.trim()
        val candidate = if (trimmed.isEmpty() || trimmed == "/") {
            root
        } else if (trimmed.startsWith("/")) {
            File(trimmed).canonicalFile
        } else {
            File(root, trimmed).canonicalFile
        }
        if (candidate.path != root.path && !candidate.path.startsWith("${root.path}${File.separator}")) {
            throw SecurityException("Chemin hors du stockage utilisateur (${root.path}) refusé.")
        }
        return candidate
    }

    private fun listFiles(rawPath: String, maxEntries: Int): Map<String, Any?> {
        val dir = resolveStorageFile(rawPath)
        if (!dir.exists() || !dir.isDirectory) {
            throw IllegalArgumentException("Dossier introuvable : ${dir.path}")
        }
        val children = (dir.listFiles() ?: emptyArray())
            .sortedWith(compareBy<File>({ !it.isDirectory }, { it.name.lowercase() }))
        val entries = children.take(maxEntries).map { f ->
            mapOf(
                "name" to f.name,
                "path" to f.absolutePath,
                "isDir" to f.isDirectory,
                "sizeBytes" to if (f.isFile) f.length() else 0L,
                "modifiedMs" to f.lastModified(),
            )
        }
        return mapOf(
            "path" to dir.absolutePath,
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
        val root = resolveStorageFile(rootPath)
        if (!root.exists() || !root.isDirectory) {
            throw IllegalArgumentException("Dossier introuvable : ${root.path}")
        }
        val q = query.trim().lowercase()
        val ext = extension.trim().lowercase().removePrefix(".")
        val matches = mutableListOf<Map<String, Any?>>()
        var visitedDirs = 0

        fun walk(dir: File, depth: Int) {
            if (depth > 5 || matches.size >= limit || visitedDirs >= 400) return
            visitedDirs++
            val list = dir.listFiles() ?: return
            for (f in list) {
                if (matches.size >= limit) return
                if (f.isDirectory) {
                    if (f.name == "Android" && depth == 0) continue
                    walk(f, depth + 1)
                } else if (f.isFile) {
                    if (f.length() < minSizeBytes) continue
                    if (q.isNotEmpty() && !f.name.lowercase().contains(q)) continue
                    if (ext.isNotEmpty() && f.extension.lowercase() != ext) continue
                    matches.add(
                        mapOf(
                            "name" to f.name,
                            "path" to f.absolutePath,
                            "sizeBytes" to f.length(),
                            "modifiedMs" to f.lastModified(),
                        ),
                    )
                }
            }
        }

        walk(root, 0)
        return matches
    }

    private fun readTextFile(rawPath: String, maxChars: Int): Map<String, Any?> {
        val file = resolveStorageFile(rawPath)
        if (!file.exists() || !file.isFile) {
            throw IllegalArgumentException("Fichier introuvable : ${file.path}")
        }
        val maxReadBytes = (maxChars * 4L).coerceAtMost(262_144L).toInt()
        val bytes = file.inputStream().use { input ->
            val buf = ByteArray(maxReadBytes)
            val n = input.read(buf)
            if (n <= 0) ByteArray(0) else buf.copyOf(n)
        }
        val full = String(bytes, Charsets.UTF_8)
        val truncated = file.length() > maxReadBytes || full.length > maxChars
        val content = if (full.length > maxChars) full.substring(0, maxChars) else full
        return mapOf(
            "path" to file.absolutePath,
            "sizeBytes" to file.length(),
            "truncated" to truncated,
            "content" to content,
        )
    }

    private fun writeTextFile(rawPath: String, content: String, append: Boolean): Map<String, Any?> {
        val file = resolveStorageFile(rawPath)
        file.parentFile?.mkdirs()
        if (append && file.exists()) {
            file.appendText(content, Charsets.UTF_8)
        } else {
            file.writeText(content, Charsets.UTF_8)
        }
        return mapOf(
            "status" to "written",
            "path" to file.absolutePath,
            "sizeBytes" to file.length(),
        )
    }

    private fun ensureCalendarPermission(write: Boolean) {
        val readOk = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.READ_CALENDAR,
        ) == PackageManager.PERMISSION_GRANTED
        if (!readOk) {
            throw SecurityException("Permission READ_CALENDAR refusée. Autorisez le calendrier dans Vault.")
        }
        if (write) {
            val writeOk = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.WRITE_CALENDAR,
            ) == PackageManager.PERMISSION_GRANTED
            if (!writeOk) {
                throw SecurityException("Permission WRITE_CALENDAR refusée. Autorisez le calendrier dans Vault.")
            }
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
