package com.myagent

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

/**
 * Rolling 24-hour 40% battery safety kill-switch.
 *
 * Note: Android does not expose exact per-app OS mAh directly to standard apps.
 * This guard therefore tracks rolling battery percentage drops while Own AI's
 * foreground service is active and the device is NOT charging, combined with
 * active mic/CPU uptime counters. Only safety metrics and shutdown timestamp/reason
 * are stored—never conversation memory.
 */
class BatteryGuard(private val context: Context) {

    companion object {
        private const val PREFS_NAME = "own_ai_battery_guard"
        private const val KEY_SAMPLES = "rolling_samples_json"
        private const val KEY_MIC_UPTIME = "active_mic_uptime_ms"
        private const val KEY_CPU_UPTIME = "active_cpu_uptime_ms"
        private const val KEY_IS_KILLED = "is_killed"
        private const val KEY_SHUTDOWN_TS = "last_shutdown_ts"
        private const val KEY_SHUTDOWN_REASON = "last_shutdown_reason"
        private const val KEY_LAST_SAMPLE_TS = "last_sample_ts"

        const val WINDOW_HOURS = 24
        const val WINDOW_MS = 24L * 60L * 60L * 1000L
        const val THRESHOLD_PERCENT = 40
        private const val MAX_SAMPLES = 720
        private const val ALERT_CHANNEL_ID = "own_ai_safety_alerts"
        private const val ALERT_NOTIFICATION_ID = 4040
    }

    data class BatterySnapshot(val percent: Int, val isCharging: Boolean)

    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    @Synchronized
    fun readCurrentBattery(): BatterySnapshot {
        val intent = context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        if (intent == null) {
            return BatterySnapshot(percent = -1, isCharging = false)
        }
        val level = intent.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
        val scale = intent.getIntExtra(BatteryManager.EXTRA_SCALE, 100)
        val status = intent.getIntExtra(BatteryManager.EXTRA_STATUS, -1)
        val isCharging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
            status == BatteryManager.BATTERY_STATUS_FULL
        val pct = if (level >= 0 && scale > 0) ((level * 100) / scale).coerceIn(0, 100) else -1
        return BatterySnapshot(percent = pct, isCharging = isCharging)
    }

    @Synchronized
    fun recordActiveSample(
        micActive: Boolean,
        nowMs: Long = System.currentTimeMillis(),
    ): Boolean {
        val snapshot = readCurrentBattery()
        if (snapshot.percent < 0) return isKilled()

        val samples = pruneOldSamples(loadSamples(), nowMs)
        val lastTs = prefs.getLong(KEY_LAST_SAMPLE_TS, 0L)
        if (lastTs > 0L && nowMs > lastTs && !snapshot.isCharging) {
            val deltaMs = (nowMs - lastTs).coerceAtMost(15L * 60L * 1000L)
            val newCpu = prefs.getLong(KEY_CPU_UPTIME, 0L) + deltaMs
            val newMic = prefs.getLong(KEY_MIC_UPTIME, 0L) + (if (micActive) deltaMs else 0L)
            prefs.edit()
                .putLong(KEY_CPU_UPTIME, newCpu)
                .putLong(KEY_MIC_UPTIME, newMic)
                .apply()
        }

        val entry = JSONObject()
            .put("ts", nowMs)
            .put("pct", snapshot.percent)
            .put("charging", snapshot.isCharging)
        samples.add(entry)
        while (samples.size > MAX_SAMPLES) {
            samples.removeAt(0)
        }
        saveSamples(samples)
        prefs.edit().putLong(KEY_LAST_SAMPLE_TS, nowMs).apply()

        val drop = computeRollingDrop(samples)
        if (drop >= THRESHOLD_PERCENT && !isKilled()) {
            val reason = "24-hour active uncharged battery drop reached ${drop}% (limit: ${THRESHOLD_PERCENT}%)"
            triggerKillSwitch(reason, drop, nowMs)
            return true
        }
        return isKilled()
    }

    @Synchronized
    fun isKilled(): Boolean = prefs.getBoolean(KEY_IS_KILLED, false)

    @Synchronized
    fun triggerKillSwitch(reason: String, dropPercent: Int, nowMs: Long = System.currentTimeMillis()) {
        prefs.edit()
            .putBoolean(KEY_IS_KILLED, true)
            .putLong(KEY_SHUTDOWN_TS, nowMs)
            .putString(KEY_SHUTDOWN_REASON, reason)
            .apply()

        postKillSwitchNotification(dropPercent)

        AgentEventBus.emit(
            mapOf(
                "type" to "battery_kill_switch",
                "rollingDropPercent" to dropPercent,
                "reason" to reason,
                "timestampMs" to nowMs,
            )
        )
    }

    @Synchronized
    fun resetAfterManualRestart() {
        val nowMs = System.currentTimeMillis()
        val snapshot = readCurrentBattery()
        val list = mutableListOf<JSONObject>()
        if (snapshot.percent >= 0) {
            list.add(
                JSONObject()
                    .put("ts", nowMs)
                    .put("pct", snapshot.percent)
                    .put("charging", snapshot.isCharging)
            )
        }
        saveSamples(list)
        prefs.edit()
            .putBoolean(KEY_IS_KILLED, false)
            .putLong(KEY_MIC_UPTIME, 0L)
            .putLong(KEY_CPU_UPTIME, 0L)
            .putLong(KEY_LAST_SAMPLE_TS, nowMs)
            .apply()
    }

    @Synchronized
    fun getStatusMap(): Map<String, Any?> {
        val nowMs = System.currentTimeMillis()
        val samples = pruneOldSamples(loadSamples(), nowMs)
        saveSamples(samples)
        val snapshot = readCurrentBattery()
        val drop = computeRollingDrop(samples)
        return mapOf(
            "rollingDropPercent" to drop,
            "thresholdPercent" to THRESHOLD_PERCENT,
            "activeMicUptimeMs" to prefs.getLong(KEY_MIC_UPTIME, 0L),
            "activeCpuUptimeMs" to prefs.getLong(KEY_CPU_UPTIME, 0L),
            "isCharging" to snapshot.isCharging,
            "currentBatteryPercent" to snapshot.percent,
            "isKilled" to isKilled(),
            "lastShutdownTimestampMs" to prefs.getLong(KEY_SHUTDOWN_TS, 0L),
            "lastShutdownReason" to prefs.getString(KEY_SHUTDOWN_REASON, null),
            "windowHours" to WINDOW_HOURS,
            "sampleCount" to samples.size,
        )
    }

    private fun computeRollingDrop(samples: List<JSONObject>): Int {
        var drop = 0
        for (i in 1 until samples.size) {
            val prev = samples[i - 1]
            val curr = samples[i]
            val prevCharging = prev.optBoolean("charging", false)
            val currCharging = curr.optBoolean("charging", false)
            val prevPct = prev.optInt("pct", -1)
            val currPct = curr.optInt("pct", -1)
            if (!prevCharging && !currCharging && prevPct in 0..100 && currPct in 0..100 && prevPct > currPct) {
                drop += (prevPct - currPct)
            }
        }
        return drop
    }

    private fun pruneOldSamples(samples: List<JSONObject>, nowMs: Long): MutableList<JSONObject> {
        val cutoff = nowMs - WINDOW_MS
        return samples.filter { it.optLong("ts", 0L) >= cutoff }.toMutableList()
    }

    private fun loadSamples(): MutableList<JSONObject> {
        val raw = prefs.getString(KEY_SAMPLES, null) ?: return mutableListOf()
        return try {
            val arr = JSONArray(raw)
            val list = mutableListOf<JSONObject>()
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i)
                if (obj != null) list.add(obj)
            }
            list
        } catch (_: Exception) {
            mutableListOf()
        }
    }

    private fun saveSamples(samples: List<JSONObject>) {
        val arr = JSONArray()
        samples.forEach { arr.put(it) }
        prefs.edit().putString(KEY_SAMPLES, arr.toString()).apply()
    }

    private fun postKillSwitchNotification(dropPercent: Int) {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                ALERT_CHANNEL_ID,
                "Own AI Battery Safety Alerts",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Alerts when Own AI pauses itself due to 24-hour battery usage limits."
            }
            manager.createNotificationChannel(channel)
        }

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, ALERT_CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }

        val notification = builder
            .setSmallIcon(android.R.drawable.ic_dialog_alert)
            .setContentTitle("Own AI বন্ধ করা হয়েছে (Battery Guard)")
            .setContentText("গত ২৪ ঘণ্টায় আনচার্জড অবস্থায় ব্যাটারি ড্রপ ${dropPercent}% ছুঁয়েছে। ম্যানুয়ালি আবার চালু করুন।")
            .setAutoCancel(true)
            .build()

        try {
            manager.notify(ALERT_NOTIFICATION_ID, notification)
        } catch (_: SecurityException) {
            // POST_NOTIFICATIONS not granted on Android 13+; UI still displays shutdown banner.
        }
    }
}
