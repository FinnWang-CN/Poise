package com.qingheng.bodylog

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.AlarmClock
import android.provider.CalendarContract
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.Calendar
import java.util.TimeZone
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val CALENDAR_PERMISSION_REQUEST_CODE = 4201
        private const val BLE_PERMISSION_REQUEST_CODE = 4202
        private const val ACTIVITY_PERMISSION_REQUEST_CODE = 4203
        private const val NOTIFICATION_PERMISSION_REQUEST_CODE = 4204
    }

    private val keepPackage = "com.gotokeep.keep"
    private var pendingCalendarResult: MethodChannel.Result? = null
    private var pendingCalendarEvents: List<Map<String, Any?>>? = null
    private var pendingBlePermissionResult: MethodChannel.Result? = null
    private var pendingActivityPermissionResult: MethodChannel.Result? = null

    @Suppress("DEPRECATION")
    private fun readAppVersion(): String? = try {
        packageManager.getPackageInfo(packageName, 0).versionName
    } catch (_: Exception) {
        null
    }

    @Suppress("DEPRECATION")
    private fun keepInstalled(): Boolean = try {
        packageManager.getPackageInfo(keepPackage, 0)
        true
    } catch (_: PackageManager.NameNotFoundException) {
        false
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.qingheng.bodylog/keep")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isInstalled" -> result.success(keepInstalled())
                    "openAuthorization" -> {
                        val uri = call.argument<String>("url")?.let(Uri::parse)
                        val auth = uri?.encodedPath?.removePrefix("/")?.let(Uri::decode)?.let(Uri::parse)
                        val valid = uri?.scheme == "keep" && uri.host == "webview" &&
                            auth?.scheme == "https" && auth.host == "show.gotokeep.com" &&
                            auth.path == "/login/auth" && auth.userInfo == null &&
                            auth.port == -1 && auth.fragment == null
                        if (!valid || !keepInstalled()) {
                            result.success(false)
                        } else {
                            try {
                                // Target Keep explicitly; never hand the authorization to a browser.
                                startActivity(Intent(Intent.ACTION_VIEW, uri).setPackage(keepPackage))
                                result.success(true)
                            } catch (_: ActivityNotFoundException) {
                                result.success(false)
                            } catch (_: SecurityException) {
                                result.success(false)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.qingheng.bodylog/app")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAppVersion" -> result.success(readAppVersion())
                    "getDocumentsDir" -> result.success(filesDir.absolutePath)
                    "getCacheDir" -> result.success(cacheDir.absolutePath)
                    "getSupportedAbis" -> result.success(Build.SUPPORTED_ABIS.toList())
                    "canRequestPackageInstalls" -> result.success(canInstallUnknownPackages())
                    "openInstallUnknownAppsSettings" -> result.success(openUnknownAppInstallSettings())
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        result.success(if (path.isNullOrBlank()) false else installVerifiedApk(path))
                    }
                    "openUrl" -> {
                        val rawUrl = call.argument<String>("url")
                        result.success(if (rawUrl.isNullOrBlank()) false else openHttpsUrl(rawUrl))
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.qingheng.bodylog/ble")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasBlePermissions" -> result.success(hasBlePermissions())
                    "requestBlePermissions" -> handleRequestBlePermissions(result)
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.qingheng.bodylog/activity")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isPedometerAvailable" -> result.success(isPedometerAvailable())
                    "hasActivityPermission" -> result.success(hasActivityPermission())
                    "requestActivityPermission" -> handleRequestActivityPermission(result)
                    "readPedometerDays" -> {
                        val days = (call.argument<Int>("days") ?: 7).coerceIn(1, 30)
                        handleReadPedometerDays(days, result)
                    }
                    "setBackgroundStepTracking" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        result.success(handleSetBackgroundStepTracking(enabled))
                    }
                    "isBackgroundStepTrackingEnabled" ->
                        result.success(StepCounterStorage.isBgEnabled(this))
                    else -> result.notImplemented()
                }
            }
        startStepServiceIfEnabled()

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.qingheng.bodylog/scheduler")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "addCalendarEvents" -> {
                        val rawList = call.argument<List<*>>("events").orEmpty()
                        val events = rawList.mapNotNull { entry ->
                            @Suppress("UNCHECKED_CAST")
                            (entry as? Map<*, *>)?.entries?.associate { (k, v) -> k.toString() to v }
                        }
                        if (events.isEmpty()) {
                            result.success(mapOf("status" to "failed", "error" to "No events provided"))
                        } else {
                            handleAddCalendarEvents(events, result)
                        }
                    }
                    "openCalendarInsert" -> {
                        val args = (call.arguments as? Map<*, *>)?.entries
                            ?.associate { (k, v) -> k.toString() to v }
                            ?: emptyMap()
                        result.success(openCalendarInsert(args))
                    }
                    "setAlarm" -> {
                        val args = (call.arguments as? Map<*, *>)?.entries
                            ?.associate { (k, v) -> k.toString() to v }
                            ?: emptyMap()
                        result.success(handleSetAlarm(args))
                    }
                    "saveImageToGallery" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val fileName = call.argument<String>("fileName") ?: "poise_chart.png"
                        if (bytes == null || bytes.isEmpty()) {
                            result.success(mapOf("status" to "failed", "error" to "Empty image data"))
                        } else {
                            result.success(saveImageToGallery(bytes, fileName))
                        }
                    }
                    "shareImage" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val fileName = call.argument<String>("fileName") ?: "poise_poster.png"
                        val title = call.argument<String>("title") ?: "Share Poster"
                        val text = call.argument<String>("text")
                        if (bytes == null || bytes.isEmpty()) {
                            result.success(mapOf("status" to "failed", "error" to "Empty image data"))
                        } else {
                            result.success(shareImage(bytes, fileName, title, text))
                        }
                    }
                    "shareImages" -> {
                        val rawList = call.argument<List<*>>("images").orEmpty()
                        val images = rawList.mapIndexedNotNull { idx, entry ->
                            val map = entry as? Map<*, *> ?: return@mapIndexedNotNull null
                            val bytes = map["bytes"] as? ByteArray ?: return@mapIndexedNotNull null
                            if (bytes.isEmpty()) return@mapIndexedNotNull null
                            val name = map["fileName"]?.toString()?.ifEmpty { null }
                                ?: "poise_card_${idx + 1}.png"
                            sanitizeFileName(name, "png", "poise_card") to bytes
                        }
                        val title = call.argument<String>("title") ?: "Share Posters"
                        val text = call.argument<String>("text")
                        if (images.isEmpty()) {
                            result.success(mapOf("status" to "failed", "error" to "Empty image list"))
                        } else {
                            result.success(shareImages(images, title, text))
                        }
                    }
                    "shareTextFile" -> {
                        val content = call.argument<String>("content")
                        val fileName = call.argument<String>("fileName") ?: "poise_export.csv"
                        val mimeType = call.argument<String>("mimeType") ?: "text/csv"
                        val title = call.argument<String>("title") ?: "Share Table"
                        if (content.isNullOrEmpty()) {
                            result.success(mapOf("status" to "failed", "error" to "Empty file content"))
                        } else {
                            result.success(shareTextFile(content, fileName, mimeType, title))
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun hasCalendarPermissions(): Boolean =
        ContextCompat.checkSelfPermission(this, Manifest.permission.READ_CALENDAR) ==
            PackageManager.PERMISSION_GRANTED &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.WRITE_CALENDAR) ==
            PackageManager.PERMISSION_GRANTED

    private fun handleAddCalendarEvents(
        events: List<Map<String, Any?>>,
        result: MethodChannel.Result,
    ) {
        if (hasCalendarPermissions()) {
            result.success(insertCalendarEvents(events))
            return
        }
        pendingCalendarResult?.success(mapOf("status" to "cancelled"))
        pendingCalendarResult = result
        pendingCalendarEvents = events
        ActivityCompat.requestPermissions(
            this,
            arrayOf(
                Manifest.permission.READ_CALENDAR,
                Manifest.permission.WRITE_CALENDAR,
            ),
            CALENDAR_PERMISSION_REQUEST_CODE,
        )
    }

    private fun requiredBlePermissions(): List<String> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            listOf(
                Manifest.permission.BLUETOOTH_SCAN,
                Manifest.permission.BLUETOOTH_CONNECT,
            )
        } else {
            listOf(Manifest.permission.ACCESS_FINE_LOCATION)
        }

    private fun hasBlePermissions(): Boolean = requiredBlePermissions().all {
        ContextCompat.checkSelfPermission(this, it) == PackageManager.PERMISSION_GRANTED
    }

    private fun handleRequestBlePermissions(result: MethodChannel.Result) {
        val missing = requiredBlePermissions().filter {
            ContextCompat.checkSelfPermission(this, it) != PackageManager.PERMISSION_GRANTED
        }
        if (missing.isEmpty()) {
            result.success(true)
            return
        }
        pendingBlePermissionResult?.success(false)
        pendingBlePermissionResult = result
        ActivityCompat.requestPermissions(
            this,
            missing.toTypedArray(),
            BLE_PERMISSION_REQUEST_CODE,
        )
    }

    override fun onResume() {
        super.onResume()
        startStepServiceIfEnabled()
    }

    private fun canInstallUnknownPackages(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls()

    private fun openUnknownAppInstallSettings(): Boolean = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val intent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName"),
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } else {
            false
        }
    } catch (_: Exception) {
        false
    }

    private fun installVerifiedApk(rawPath: String): Boolean = try {
        val file = File(rawPath)
        val allowedDir = File(cacheDir, "apk_updates").canonicalPath + File.separator
        if (!file.exists() || !file.isFile || !file.canonicalPath.startsWith(allowedDir)) {
            false
        } else {
            val contentUri = FileProvider.getUriForFile(
                this,
                "$packageName.poise.fileprovider",
                file,
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(contentUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        }
    } catch (_: Exception) {
        false
    }

    private fun openHttpsUrl(rawUrl: String): Boolean = try {
        val uri = Uri.parse(rawUrl)
        if (uri.scheme != "https" || uri.host.isNullOrBlank()) {
            false
        } else {
            startActivity(Intent(Intent.ACTION_VIEW, uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        }
    } catch (_: Exception) {
        false
    }

    private fun isPedometerAvailable(): Boolean {
        val sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        return packageManager.hasSystemFeature(PackageManager.FEATURE_SENSOR_STEP_COUNTER) &&
            sensorManager?.getDefaultSensor(Sensor.TYPE_STEP_COUNTER) != null
    }

    private fun hasActivityPermission(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.ACTIVITY_RECOGNITION,
            ) == PackageManager.PERMISSION_GRANTED

    private fun handleRequestActivityPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || hasActivityPermission()) {
            result.success(true)
            return
        }
        pendingActivityPermissionResult?.success(false)
        pendingActivityPermissionResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.ACTIVITY_RECOGNITION),
            ACTIVITY_PERMISSION_REQUEST_CODE,
        )
    }

    private fun handleReadPedometerDays(days: Int, result: MethodChannel.Result) {
        if (!hasActivityPermission() || !isPedometerAvailable()) {
            result.success(StepCounterStorage.readHistory(this, days))
            return
        }
        val sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        val sensor = sensorManager?.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
        if (sensorManager == null || sensor == null) {
            result.success(StepCounterStorage.readHistory(this, days))
            return
        }
        val finished = AtomicBoolean(false)
        val mainHandler = Handler(Looper.getMainLooper())
        lateinit var listener: SensorEventListener
        listener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent?) {
                if (event?.sensor?.type != Sensor.TYPE_STEP_COUNTER) return
                val rawSteps = event.values.firstOrNull()?.toLong() ?: return
                if (!finished.compareAndSet(false, true)) return
                sensorManager.unregisterListener(listener)
                StepCounterStorage.recordCounterSample(
                    context = this@MainActivity,
                    rawSteps = rawSteps,
                    elapsedMs = SystemClock.elapsedRealtime(),
                    nowMs = System.currentTimeMillis(),
                )
                mainHandler.post {
                    result.success(StepCounterStorage.readHistory(this@MainActivity, days))
                }
            }

            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
        }
        val registered = sensorManager.registerListener(
            listener,
            sensor,
            SensorManager.SENSOR_DELAY_NORMAL,
        )
        if (!registered) {
            result.success(StepCounterStorage.readHistory(this, days))
            return
        }
        mainHandler.postDelayed({
            if (!finished.compareAndSet(false, true)) return@postDelayed
            sensorManager.unregisterListener(listener)
            result.success(StepCounterStorage.readHistory(this@MainActivity, days))
        }, 1200L)
    }

    private fun startStepServiceIfEnabled() {
        if (!StepCounterStorage.isBgEnabled(this) || !hasActivityPermission() || !isPedometerAvailable()) {
            return
        }
        try {
            val intent = Intent(this, StepCounterService::class.java)
            ContextCompat.startForegroundService(this, intent)
        } catch (_: Exception) {
        }
    }

    private fun handleSetBackgroundStepTracking(enabled: Boolean): Boolean {
        if (!enabled) {
            StepCounterStorage.setBgEnabled(this, false)
            return try {
                stopService(Intent(this, StepCounterService::class.java))
                true
            } catch (_: Exception) {
                true
            }
        }
        if (!hasActivityPermission() || !isPedometerAvailable()) {
            StepCounterStorage.setBgEnabled(this, false)
            return false
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                NOTIFICATION_PERMISSION_REQUEST_CODE,
            )
        }
        StepCounterStorage.setBgEnabled(this, true)
        return try {
            ContextCompat.startForegroundService(this, Intent(this, StepCounterService::class.java))
            true
        } catch (_: Exception) {
            StepCounterStorage.setBgEnabled(this, false)
            false
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == BLE_PERMISSION_REQUEST_CODE) {
            val callback = pendingBlePermissionResult
            pendingBlePermissionResult = null
            val granted = grantResults.isNotEmpty() &&
                grantResults.all { it == PackageManager.PERMISSION_GRANTED }
            callback?.success(granted)
            return
        }
        if (requestCode == ACTIVITY_PERMISSION_REQUEST_CODE) {
            val callback = pendingActivityPermissionResult
            pendingActivityPermissionResult = null
            val granted = grantResults.isNotEmpty() &&
                grantResults.all { it == PackageManager.PERMISSION_GRANTED }
            callback?.success(granted)
            return
        }
        if (requestCode == NOTIFICATION_PERMISSION_REQUEST_CODE) {
            return
        }
        if (requestCode != CALENDAR_PERMISSION_REQUEST_CODE) return

        val callback = pendingCalendarResult
        val events = pendingCalendarEvents
        pendingCalendarResult = null
        pendingCalendarEvents = null
        if (callback == null || events == null) return

        val granted = grantResults.isNotEmpty() &&
            grantResults.all { it == PackageManager.PERMISSION_GRANTED }
        if (granted) {
            callback.success(insertCalendarEvents(events))
        } else if (events.size == 1) {
            callback.success(openCalendarInsert(events.first()))
        } else {
            callback.success(mapOf("status" to "permission_denied"))
        }
    }

    private fun findWritableCalendarId(): Long? {
        val projection = arrayOf(
            CalendarContract.Calendars._ID,
            CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL,
            CalendarContract.Calendars.IS_PRIMARY,
            CalendarContract.Calendars.VISIBLE,
        )
        var bestId: Long? = null
        var bestScore = -1
        try {
            contentResolver.query(
                CalendarContract.Calendars.CONTENT_URI,
                projection,
                "${CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL} >= ?",
                arrayOf(CalendarContract.Calendars.CAL_ACCESS_CONTRIBUTOR.toString()),
                null,
            )?.use { cursor ->
                val idIdx = cursor.getColumnIndex(CalendarContract.Calendars._ID)
                val primaryIdx = cursor.getColumnIndex(CalendarContract.Calendars.IS_PRIMARY)
                val visibleIdx = cursor.getColumnIndex(CalendarContract.Calendars.VISIBLE)
                while (cursor.moveToNext()) {
                    if (idIdx < 0) continue
                    val id = cursor.getLong(idIdx)
                    val isPrimary = if (primaryIdx >= 0) cursor.getInt(primaryIdx) == 1 else false
                    val isVisible = if (visibleIdx >= 0) cursor.getInt(visibleIdx) == 1 else true
                    val score = (if (isPrimary) 2 else 0) + (if (isVisible) 1 else 0)
                    if (score > bestScore) {
                        bestScore = score
                        bestId = id
                    }
                }
            }
        } catch (_: SecurityException) {
            return null
        }
        return bestId
    }

    private fun insertCalendarEvents(events: List<Map<String, Any?>>): Map<String, Any> {
        val calendarId = findWritableCalendarId()
        if (calendarId == null) {
            return if (events.size == 1) {
                openCalendarInsert(events.first())
            } else {
                mapOf("status" to "no_calendar")
            }
        }

        val tzId = TimeZone.getDefault().id
        var addedCount = 0
        var failedCount = 0

        for (ev in events) {
            val title = (ev["title"] as? String)?.trim().orEmpty()
            val description = (ev["description"] as? String)?.trim().orEmpty()
            val startMillis = (ev["startMillis"] as? Number)?.toLong() ?: 0L
            val endMillis = (ev["endMillis"] as? Number)?.toLong() ?: 0L
            val durationMinutes = ((ev["durationMinutes"] as? Number)?.toInt() ?: 45).coerceIn(5, 720)
            val reminderMinutes = ((ev["reminderMinutes"] as? Number)?.toInt() ?: 15).coerceIn(0, 1440)
            val rrule = (ev["rrule"] as? String)?.trim().orEmpty()

            if (title.isEmpty() || startMillis <= 0L) {
                failedCount++
                continue
            }

            val values = ContentValues().apply {
                put(CalendarContract.Events.CALENDAR_ID, calendarId)
                put(CalendarContract.Events.TITLE, title)
                if (description.isNotEmpty()) {
                    put(CalendarContract.Events.DESCRIPTION, description)
                }
                put(CalendarContract.Events.DTSTART, startMillis)
                put(CalendarContract.Events.EVENT_TIMEZONE, tzId)
                if (rrule.isNotEmpty()) {
                    // Android CalendarContract requires DURATION instead of DTEND for recurring events.
                    put(CalendarContract.Events.RRULE, rrule)
                    put(CalendarContract.Events.DURATION, "P${durationMinutes}M")
                } else {
                    val safeEnd = if (endMillis > startMillis) {
                        endMillis
                    } else {
                        startMillis + durationMinutes * 60_000L
                    }
                    put(CalendarContract.Events.DTEND, safeEnd)
                }
            }

            try {
                val uri = contentResolver.insert(CalendarContract.Events.CONTENT_URI, values)
                val eventId = uri?.lastPathSegment?.toLongOrNull()
                if (eventId != null) {
                    addedCount++
                    if (reminderMinutes > 0) {
                        try {
                            val reminderValues = ContentValues().apply {
                                put(CalendarContract.Reminders.EVENT_ID, eventId)
                                put(CalendarContract.Reminders.MINUTES, reminderMinutes)
                                put(
                                    CalendarContract.Reminders.METHOD,
                                    CalendarContract.Reminders.METHOD_ALERT,
                                )
                            }
                            contentResolver.insert(
                                CalendarContract.Reminders.CONTENT_URI,
                                reminderValues,
                            )
                        } catch (_: Exception) {
                            // Keep the inserted event even if a vendor calendar ignores reminders.
                        }
                    }
                } else {
                    failedCount++
                }
            } catch (_: Exception) {
                failedCount++
            }
        }

        return if (addedCount > 0) {
            mapOf(
                "status" to "added",
                "addedCount" to addedCount,
                "failedCount" to failedCount,
            )
        } else {
            mapOf("status" to "failed", "error" to "Calendar insert failed")
        }
    }

    private fun openCalendarInsert(ev: Map<String, Any?>): Map<String, Any> {
        val title = (ev["title"] as? String)?.trim().orEmpty()
        val description = (ev["description"] as? String)?.trim().orEmpty()
        val startMillis = (ev["startMillis"] as? Number)?.toLong() ?: 0L
        val endMillis = (ev["endMillis"] as? Number)?.toLong() ?: 0L
        val durationMinutes = ((ev["durationMinutes"] as? Number)?.toInt() ?: 45).coerceIn(5, 720)
        val rrule = (ev["rrule"] as? String)?.trim().orEmpty()

        val safeEnd = if (endMillis > startMillis) {
            endMillis
        } else {
            startMillis + durationMinutes * 60_000L
        }

        val intent = Intent(Intent.ACTION_INSERT)
            .setData(CalendarContract.Events.CONTENT_URI)
            .putExtra(CalendarContract.Events.TITLE, title)
            .putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, startMillis)
            .putExtra(CalendarContract.EXTRA_EVENT_END_TIME, safeEnd)
        if (description.isNotEmpty()) {
            intent.putExtra(CalendarContract.Events.DESCRIPTION, description)
        }
        if (rrule.isNotEmpty()) {
            intent.putExtra(CalendarContract.Events.RRULE, rrule)
        }

        return try {
            startActivity(intent)
            mapOf("status" to "opened_ui")
        } catch (_: ActivityNotFoundException) {
            mapOf("status" to "failed", "error" to "No calendar app found")
        } catch (_: SecurityException) {
            mapOf("status" to "failed", "error" to "Calendar intent denied")
        }
    }

    private fun handleSetAlarm(args: Map<String, Any?>): Map<String, Any> {
        val hour = (args["hour"] as? Number)?.toInt() ?: -1
        val minute = (args["minute"] as? Number)?.toInt() ?: -1
        if (hour !in 0..23 || minute !in 0..59) {
            return mapOf("status" to "failed", "error" to "Invalid alarm time")
        }

        val message = (args["message"] as? String)?.trim().orEmpty()
        val skipUi = (args["skipUi"] as? Boolean) ?: true
        val rawDays = (args["days"] as? List<*>).orEmpty()
        val calendarDays = ArrayList<Int>()
        for (item in rawDays) {
            val iso = (item as? Number)?.toInt() ?: continue
            val mapped = when (iso) {
                1 -> Calendar.MONDAY
                2 -> Calendar.TUESDAY
                3 -> Calendar.WEDNESDAY
                4 -> Calendar.THURSDAY
                5 -> Calendar.FRIDAY
                6 -> Calendar.SATURDAY
                7 -> Calendar.SUNDAY
                else -> null
            }
            if (mapped != null && !calendarDays.contains(mapped)) {
                calendarDays.add(mapped)
            }
        }

        fun buildIntent(skip: Boolean): Intent = Intent(AlarmClock.ACTION_SET_ALARM).apply {
            putExtra(AlarmClock.EXTRA_HOUR, hour)
            putExtra(AlarmClock.EXTRA_MINUTES, minute)
            putExtra(AlarmClock.EXTRA_SKIP_UI, skip)
            if (message.isNotEmpty()) {
                putExtra(AlarmClock.EXTRA_MESSAGE, message)
            }
            if (calendarDays.isNotEmpty()) {
                putIntegerArrayListExtra(AlarmClock.EXTRA_DAYS, calendarDays)
            }
        }

        return try {
            startActivity(buildIntent(skipUi))
            mapOf("status" to if (skipUi) "set" else "opened_ui")
        } catch (_: SecurityException) {
            if (skipUi) {
                try {
                    startActivity(buildIntent(false))
                    mapOf("status" to "opened_ui")
                } catch (_: Exception) {
                    mapOf("status" to "failed", "error" to "Alarm permission denied")
                }
            } else {
                mapOf("status" to "failed", "error" to "Alarm permission denied")
            }
        } catch (_: ActivityNotFoundException) {
            mapOf("status" to "failed", "error" to "No clock app found")
        }
    }

    private fun saveImageToGallery(bytes: ByteArray, rawFileName: String): Map<String, Any> {
        val cleaned = rawFileName
            .replace(Regex("[^a-zA-Z0-9._-]"), "_")
            .ifEmpty { "poise_chart_${System.currentTimeMillis()}.png" }
        val safeFileName = if (cleaned.endsWith(".png", ignoreCase = true)) cleaned else "$cleaned.png"

        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, safeFileName)
                    put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                    put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/Poise")
                    put(MediaStore.Images.Media.IS_PENDING, 1)
                }
                val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                    ?: return mapOf("status" to "failed", "error" to "MediaStore insert failed")
                try {
                    contentResolver.openOutputStream(uri)?.use { stream ->
                        stream.write(bytes)
                        stream.flush()
                    } ?: return mapOf("status" to "failed", "error" to "Could not open output stream")

                    val readyValues = ContentValues().apply {
                        put(MediaStore.Images.Media.IS_PENDING, 0)
                    }
                    contentResolver.update(uri, readyValues, null, null)
                } catch (e: Exception) {
                    contentResolver.delete(uri, null, null)
                    throw e
                }
                mapOf("status" to "saved", "fileName" to safeFileName)
            } else {
                val dir = File(
                    getExternalFilesDir(Environment.DIRECTORY_PICTURES),
                    "Poise",
                )
                if (!dir.exists()) dir.mkdirs()
                val outFile = File(dir, safeFileName)
                FileOutputStream(outFile).use { stream ->
                    stream.write(bytes)
                    stream.flush()
                }
                MediaScannerConnection.scanFile(
                    this,
                    arrayOf(outFile.absolutePath),
                    arrayOf("image/png"),
                    null,
                )
                mapOf("status" to "saved", "fileName" to safeFileName)
            }
        } catch (e: Exception) {
            mapOf("status" to "failed", "error" to (e.message ?: "Save failed"))
        }
    }

    private fun sanitizeFileName(raw: String, ext: String, prefix: String): String {
        val cleaned = raw
            .replace(Regex("[^a-zA-Z0-9._-]"), "_")
            .ifEmpty { "${prefix}_${System.currentTimeMillis()}.$ext" }
        return if (cleaned.endsWith(".$ext", ignoreCase = true)) cleaned else "$cleaned.$ext"
    }

    private fun shareImage(
        bytes: ByteArray,
        rawFileName: String,
        title: String,
        text: String?,
    ): Map<String, Any> = shareCacheBytes(
        bytes = bytes,
        subDir = "shared_posters",
        safeFileName = sanitizeFileName(rawFileName, "png", "poise_poster"),
        mimeType = "image/png",
        title = title,
        text = text,
    )

    private fun shareTextFile(
        content: String,
        rawFileName: String,
        mimeType: String,
        title: String,
    ): Map<String, Any> = shareCacheBytes(
        bytes = content.toByteArray(Charsets.UTF_8),
        subDir = "shared_exports",
        safeFileName = sanitizeFileName(rawFileName, "csv", "poise_export"),
        mimeType = mimeType,
        title = title,
    )

    private fun shareImages(
        images: List<Pair<String, ByteArray>>,
        title: String,
        text: String?,
    ): Map<String, Any> {
        if (images.size == 1) {
            return shareCacheBytes(
                bytes = images.first().second,
                subDir = "shared_posters",
                safeFileName = images.first().first,
                mimeType = "image/png",
                title = title,
                text = text,
            )
        }
        return try {
            val dir = prepareShareCacheDir("shared_posters")
            val uris = ArrayList<Uri>(images.size)
            for ((idx, item) in images.withIndex()) {
                val safeName = sanitizeFileName(item.first, "png", "poise_card_${idx + 1}")
                val outFile = File(dir, safeName)
                FileOutputStream(outFile).use { stream ->
                    stream.write(item.second)
                    stream.flush()
                }
                uris.add(
                    FileProvider.getUriForFile(
                        this,
                        "$packageName.poise.fileprovider",
                        outFile,
                    ),
                )
            }
            val clip = ClipData.newUri(contentResolver, images.first().first, uris.first()).apply {
                for (i in 1 until uris.size) {
                    addItem(ClipData.Item(uris[i]))
                }
            }
            val sendIntent = Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                type = "image/png"
                putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                if (!text.isNullOrBlank()) {
                    putExtra(Intent.EXTRA_TEXT, text)
                }
                clipData = clip
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(sendIntent, title).apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(chooser)
            mapOf("status" to "shared")
        } catch (_: ActivityNotFoundException) {
            mapOf("status" to "failed", "error" to "No share target found")
        } catch (_: SecurityException) {
            mapOf("status" to "failed", "error" to "Share permission denied")
        } catch (e: Exception) {
            mapOf("status" to "failed", "error" to (e.message ?: "Share failed"))
        }
    }

    private fun prepareShareCacheDir(subDir: String): File {
        val dir = File(cacheDir, subDir)
        if (!dir.exists()) dir.mkdirs()

        val cutoff = System.currentTimeMillis() - 3_600_000L
        dir.listFiles()?.forEach { oldFile ->
            if (oldFile.isFile && oldFile.lastModified() < cutoff) {
                try {
                    oldFile.delete()
                } catch (_: Exception) {
                    // Best-effort cleanup of stale shared files.
                }
            }
        }
        return dir
    }

    private fun shareCacheBytes(
        bytes: ByteArray,
        subDir: String,
        safeFileName: String,
        mimeType: String,
        title: String,
        text: String? = null,
    ): Map<String, Any> {
        return try {
            val dir = prepareShareCacheDir(subDir)

            val outFile = File(dir, safeFileName)
            FileOutputStream(outFile).use { stream ->
                stream.write(bytes)
                stream.flush()
            }

            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.poise.fileprovider",
                outFile,
            )
            val sendIntent = Intent(Intent.ACTION_SEND).apply {
                type = mimeType
                putExtra(Intent.EXTRA_STREAM, uri)
                if (!text.isNullOrBlank()) {
                    putExtra(Intent.EXTRA_TEXT, text)
                }
                clipData = ClipData.newUri(contentResolver, safeFileName, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(sendIntent, title).apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(chooser)
            mapOf("status" to "shared")
        } catch (_: ActivityNotFoundException) {
            mapOf("status" to "failed", "error" to "No share target found")
        } catch (_: SecurityException) {
            mapOf("status" to "failed", "error" to "Share permission denied")
        } catch (e: Exception) {
            mapOf("status" to "failed", "error" to (e.message ?: "Share failed"))
        }
    }
}
