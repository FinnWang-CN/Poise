package com.qingheng.bodylog

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.IBinder
import android.os.SystemClock
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import org.json.JSONObject
import java.text.NumberFormat
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.concurrent.TimeUnit
import kotlin.math.max
import kotlin.math.min

object StepCounterStorage {
    private const val PREFS_NAME = "poise_step_tracker"
    private const val KEY_ANCHOR_DATE = "anchor_date"
    private const val KEY_ANCHOR_RAW = "anchor_raw"
    private const val KEY_ANCHOR_ELAPSED = "anchor_elapsed_ms"
    private const val KEY_ANCHOR_UPDATED = "anchor_updated_ms"
    private const val KEY_ANCHOR_TODAY_STEPS = "anchor_today_steps"
    private const val KEY_BG_ENABLED = "bg_enabled"
    private const val KEY_HISTORY_JSON = "history_json"
    private const val MAX_HISTORY_DAYS = 60

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    private fun dateKey(timeMs: Long): String {
        val sdf = SimpleDateFormat("yyyy-MM-dd", Locale.US)
        return sdf.format(Date(timeMs))
    }

    private fun startOfDayMs(timeMs: Long): Long {
        val cal = Calendar.getInstance()
        cal.timeInMillis = timeMs
        cal.set(Calendar.HOUR_OF_DAY, 0)
        cal.set(Calendar.MINUTE, 0)
        cal.set(Calendar.SECOND, 0)
        cal.set(Calendar.MILLISECOND, 0)
        return cal.timeInMillis
    }

    private fun dayDiff(prevKey: String, todayKey: String): Int {
        return try {
            val sdf = SimpleDateFormat("yyyy-MM-dd", Locale.US)
            val prevDate = sdf.parse(prevKey) ?: return 999
            val todayDate = sdf.parse(todayKey) ?: return 999
            val diffMs = startOfDayMs(todayDate.time) - startOfDayMs(prevDate.time)
            TimeUnit.MILLISECONDS.toDays(diffMs).toInt()
        } catch (_: Exception) {
            999
        }
    }

    @Synchronized
    fun isBgEnabled(context: Context): Boolean =
        prefs(context).getBoolean(KEY_BG_ENABLED, false)

    @Synchronized
    fun setBgEnabled(context: Context, enabled: Boolean) {
        prefs(context).edit().putBoolean(KEY_BG_ENABLED, enabled).apply()
    }

    @Synchronized
    fun recordCounterSample(
        context: Context,
        rawSteps: Long,
        elapsedMs: Long,
        nowMs: Long,
    ): Int {
        val p = prefs(context)
        val safeRaw = max(0L, rawSteps)
        val safeElapsed = max(0L, elapsedMs)
        val todayKey = dateKey(nowMs)
        val bootMs = nowMs - safeElapsed
        val bootedToday = bootMs >= startOfDayMs(nowMs)

        val prevDate = p.getString(KEY_ANCHOR_DATE, null)
        val prevRaw = p.getLong(KEY_ANCHOR_RAW, 0L)
        val prevElapsed = p.getLong(KEY_ANCHOR_ELAPSED, 0L)
        val prevUpdated = p.getLong(KEY_ANCHOR_UPDATED, 0L)
        val prevTodaySteps = p.getInt(KEY_ANCHOR_TODAY_STEPS, 0)

        val nextTodaySteps: Int
        if (prevDate.isNullOrEmpty()) {
            nextTodaySteps = if (bootedToday) min(safeRaw, 300_000L).toInt() else 0
        } else {
            val rebooted = safeElapsed < prevElapsed || safeRaw < prevRaw
            val delta = if (rebooted) safeRaw else (safeRaw - prevRaw)
            val diffDays = dayDiff(prevDate, todayKey)
            nextTodaySteps = when {
                diffDays == 0 -> max(0L, prevTodaySteps.toLong() + delta).toInt()
                diffDays < 0 -> prevTodaySteps
                rebooted -> if (bootedToday) safeRaw.toInt() else 0
                diffDays == 1 && Calendar.getInstance().apply { timeInMillis = prevUpdated }
                    .get(Calendar.HOUR_OF_DAY) >= 21 -> max(0L, min(delta, 100_000L)).toInt()
                else -> 0
            }
        }
        val clampedToday = min(max(0, nextTodaySteps), 300_000)

        val history = try {
            JSONObject(p.getString(KEY_HISTORY_JSON, "{}") ?: "{}")
        } catch (_: Exception) {
            JSONObject()
        }
        val prevStoredToday = history.optInt(todayKey, 0)
        val mergedToday = max(prevStoredToday, clampedToday)
        history.put(todayKey, mergedToday)

        val keys = history.keys().asSequence().toList().sorted()
        if (keys.size > MAX_HISTORY_DAYS) {
            for (k in keys.take(keys.size - MAX_HISTORY_DAYS)) {
                history.remove(k)
            }
        }

        p.edit()
            .putString(KEY_ANCHOR_DATE, todayKey)
            .putLong(KEY_ANCHOR_RAW, safeRaw)
            .putLong(KEY_ANCHOR_ELAPSED, safeElapsed)
            .putLong(KEY_ANCHOR_UPDATED, nowMs)
            .putInt(KEY_ANCHOR_TODAY_STEPS, mergedToday)
            .putString(KEY_HISTORY_JSON, history.toString())
            .apply()

        return mergedToday
    }

    @Synchronized
    fun readHistory(context: Context, maxDays: Int): List<Map<String, Any>> {
        val safeDays = maxDays.coerceIn(1, 60)
        val history = try {
            JSONObject(prefs(context).getString(KEY_HISTORY_JSON, "{}") ?: "{}")
        } catch (_: Exception) {
            return emptyList()
        }
        val cal = Calendar.getInstance()
        val results = mutableListOf<Map<String, Any>>()
        for (i in 0 until safeDays) {
            val key = dateKey(cal.timeInMillis)
            if (history.has(key)) {
                val steps = history.optInt(key, 0)
                if (steps > 0) {
                    results.add(mapOf("date" to key, "steps" to steps))
                }
            }
            cal.add(Calendar.DAY_OF_YEAR, -1)
        }
        return results.sortedBy { it["date"] as String }
    }

    @Synchronized
    fun todaySteps(context: Context): Int {
        val todayKey = dateKey(System.currentTimeMillis())
        val history = try {
            JSONObject(prefs(context).getString(KEY_HISTORY_JSON, "{}") ?: "{}")
        } catch (_: Exception) {
            return 0
        }
        return history.optInt(todayKey, 0)
    }
}

class StepCounterService : Service(), SensorEventListener {
    companion object {
        const val CHANNEL_ID = "poise_step_counter"
        const val NOTIFICATION_ID = 4210
        private const val BATCH_LATENCY_US = 60_000_000 // 60s hardware batching
    }

    private var sensorManager: SensorManager? = null
    private var stepSensor: Sensor? = null
    private var dateReceiverRegistered = false

    private val dateChangedReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == Intent.ACTION_DATE_CHANGED) {
                sensorManager?.flush(this@StepCounterService)
                updateNotification(StepCounterStorage.todaySteps(this@StepCounterService))
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        if (!hasActivityPermission()) {
            stopSelf()
            return
        }
        ensureNotificationChannel()
        val notification = buildNotification(StepCounterStorage.todaySteps(this))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_HEALTH,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }

        sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        stepSensor = sensorManager?.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
        if (stepSensor == null) {
            stopSelf()
            return
        }
        sensorManager?.registerListener(
            this,
            stepSensor,
            SensorManager.SENSOR_DELAY_NORMAL,
            BATCH_LATENCY_US,
        )

        val filter = IntentFilter(Intent.ACTION_DATE_CHANGED)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(dateChangedReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(dateChangedReceiver, filter)
        }
        dateReceiverRegistered = true
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!hasActivityPermission() || !StepCounterStorage.isBgEnabled(this)) {
            stopSelf()
            return START_NOT_STICKY
        }
        updateNotification(StepCounterStorage.todaySteps(this))
        return START_STICKY
    }

    override fun onSensorChanged(event: SensorEvent?) {
        if (event?.sensor?.type != Sensor.TYPE_STEP_COUNTER) return
        val rawSteps = event.values.firstOrNull()?.toLong() ?: return
        val elapsedMs = SystemClock.elapsedRealtime()
        val today = StepCounterStorage.recordCounterSample(
            context = this,
            rawSteps = rawSteps,
            elapsedMs = elapsedMs,
            nowMs = System.currentTimeMillis(),
        )
        updateNotification(today)
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        sensorManager?.unregisterListener(this)
        if (dateReceiverRegistered) {
            try {
                unregisterReceiver(dateChangedReceiver)
            } catch (_: IllegalArgumentException) {
            }
            dateReceiverRegistered = false
        }
        super.onDestroy()
    }

    private fun hasActivityPermission(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.ACTIVITY_RECOGNITION,
            ) == PackageManager.PERMISSION_GRANTED

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java) ?: return
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Poise 步数记录",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "用于在后台持续记录当日硬件计步数据"
                setShowBadge(false)
                enableVibration(false)
                setSound(null, null)
            }
            manager.createNotificationChannel(channel)
        }
    }

    private fun buildNotification(steps: Int): Notification {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pendingIntent = PendingIntent.getActivity(this, 0, launchIntent, piFlags)
        val formatted = NumberFormat.getIntegerInstance().format(steps)
        val text = if (steps > 0) "今日已记录 $formatted 步" else "正在等待硬件计步数据"
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Poise 步数记录")
            .setContentText(text)
            .setOngoing(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setContentIntent(pendingIntent)
            .build()
    }

    private fun updateNotification(steps: Int) {
        val manager = getSystemService(NotificationManager::class.java) ?: return
        manager.notify(NOTIFICATION_ID, buildNotification(steps))
    }
}
