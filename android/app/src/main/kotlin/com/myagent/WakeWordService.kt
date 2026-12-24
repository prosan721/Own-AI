package com.myagent

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager

/**
 * Pluggable offline wake-word engine interface.
 *
 * Attach Vosk, openWakeWord, or Porcupine by implementing this interface
 * and registering it via [WakeWordService.setCustomEngineFactory] without
 * requiring paid keys or large binary assets for default builds.
 */
interface WakeWordEngine {
    val engineName: String
    val isListening: Boolean
    fun start(wakePhrase: String, language: String, onDetected: (String) -> Unit)
    fun stop()
}

/**
 * Build-safe default wake-word engine used when no offline native model file
 * (Vosk / openWakeWord / Porcupine) has been attached yet. Keeps background
 * power usage minimal while keeping the foreground service & BatteryGuard
 * lifecycle fully functional.
 */
class BuildSafeDefaultWakeEngine : WakeWordEngine {
    override val engineName: String = "BuildSafeStandbyEngine (attach Vosk/openWakeWord/Porcupine)"
    override var isListening: Boolean = false
        private set

    override fun start(wakePhrase: String, language: String, onDetected: (String) -> Unit) {
        isListening = true
        // Extension hook: open low-power 16kHz AudioRecord ring buffer here and feed
        // frames to your offline wake-word model, invoking onDetected(wakePhrase)
        // when the confidence score crosses threshold.
    }

    override fun stop() {
        isListening = false
    }
}

/**
 * Low-power Foreground Service supporting screen-off / locked listening.
 * Note: Android cannot wake a completely powered-off device.
 */
class WakeWordService : Service() {

    companion object {
        const val ACTION_START = "com.myagent.action.START_WAKE_SERVICE"
        const val ACTION_STOP = "com.myagent.action.STOP_WAKE_SERVICE"
        const val ACTION_SIMULATE_WAKE = "com.myagent.action.SIMULATE_WAKE"
        const val EXTRA_LANGUAGE = "extra_language"
        const val EXTRA_WAKE_PHRASE = "extra_wake_phrase"

        private const val CHANNEL_ID = "own_ai_wake_service"
        private const val NOTIFICATION_ID = 1001
        private const val SAMPLE_INTERVAL_MS = 2L * 60L * 1000L // 2 minutes low-overhead check
        private const val MAX_WAKELOCK_MS = 10L * 60L * 1000L

        @Volatile
        var isRunning: Boolean = false
            private set

        @Volatile
        var activeLanguage: String = "bn-IN"
            private set

        @Volatile
        var activeWakePhrase: String = "Own AI"
            private set

        @Volatile
        var activeEngineName: String = "BuildSafeStandbyEngine"
            private set

        private var customEngineFactory: (() -> WakeWordEngine)? = null

        fun setCustomEngineFactory(factory: (() -> WakeWordEngine)?) {
            customEngineFactory = factory
        }

        fun startService(context: Context, language: String, wakePhrase: String): Map<String, Any?> {
            val guard = BatteryGuard(context)
            if (guard.isKilled()) {
                return mapOf(
                    "started" to false,
                    "reason" to "BATTERY_GUARD_KILLED",
                    "foregroundMode" to null,
                )
            }

            val intent = Intent(context, WakeWordService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_LANGUAGE, language)
                putExtra(EXTRA_WAKE_PHRASE, wakePhrase)
            }
            val hasMic = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
            } else {
                true
            }
            return try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
                mapOf(
                    "started" to true,
                    "reason" to null,
                    "foregroundMode" to if (hasMic) "microphone+specialUse" else "specialUse",
                )
            } catch (e: Exception) {
                mapOf(
                    "started" to false,
                    "reason" to (e.message ?: "START_FAILED"),
                    "foregroundMode" to null,
                )
            }
        }

        fun stopService(context: Context) {
            val intent = Intent(context, WakeWordService::class.java).apply {
                action = ACTION_STOP
            }
            context.stopService(intent)
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private var wakeEngine: WakeWordEngine? = null
    private var batteryGuard: BatteryGuard? = null
    private val handler = Handler(Looper.getMainLooper())

    private val batteryCheckRunnable = object : Runnable {
        override fun run() {
            if (!isRunning) return
            val guard = batteryGuard ?: return
            val killed = guard.recordActiveSample(micActive = wakeEngine?.isListening == true)
            if (killed) {
                AgentEventBus.emit(
                    mapOf(
                        "type" to "service_state_changed",
                        "running" to false,
                        "reason" to "BATTERY_GUARD_KILLED",
                    )
                )
                stopSelf()
                return
            }
            refreshWakeLockIfNeeded()
            handler.postDelayed(this, SAMPLE_INTERVAL_MS)
        }
    }

    override fun onCreate() {
        super.onCreate()
        batteryGuard = BatteryGuard(this)
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopGracefully("USER_STOPPED")
                return START_NOT_STICKY
            }
            ACTION_SIMULATE_WAKE -> {
                if (isRunning) {
                    notifyWakeDetected(activeWakePhrase)
                }
                return START_STICKY
            }
        }

        val guard = batteryGuard ?: BatteryGuard(this).also { batteryGuard = it }
        if (guard.isKilled()) {
            stopGracefully("BATTERY_GUARD_KILLED")
            return START_NOT_STICKY
        }

        activeLanguage = intent?.getStringExtra(EXTRA_LANGUAGE)?.ifBlank { "bn-IN" } ?: activeLanguage
        activeWakePhrase = intent?.getStringExtra(EXTRA_WAKE_PHRASE)?.ifBlank { "Own AI" } ?: activeWakePhrase

        startInForegroundSafe()
        acquirePartialWakeLock()

        val engine = wakeEngine ?: (customEngineFactory?.invoke() ?: BuildSafeDefaultWakeEngine()).also {
            wakeEngine = it
        }
        activeEngineName = engine.engineName
        engine.start(activeWakePhrase, activeLanguage) { phrase ->
            notifyWakeDetected(phrase)
        }

        isRunning = true
        guard.recordActiveSample(micActive = engine.isListening)
        handler.removeCallbacks(batteryCheckRunnable)
        handler.postDelayed(batteryCheckRunnable, SAMPLE_INTERVAL_MS)

        AgentEventBus.emit(
            mapOf(
                "type" to "service_state_changed",
                "running" to true,
                "reason" to "STARTED",
            )
        )
        return START_STICKY
    }

    override fun onDestroy() {
        handler.removeCallbacks(batteryCheckRunnable)
        wakeEngine?.stop()
        wakeEngine = null
        releaseWakeLock()
        val wasRunning = isRunning
        isRunning = false
        if (wasRunning) {
            AgentEventBus.emit(
                mapOf(
                    "type" to "service_state_changed",
                    "running" to false,
                    "reason" to if (batteryGuard?.isKilled() == true) "BATTERY_GUARD_KILLED" else "DESTROYED",
                )
            )
        }
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun stopGracefully(reason: String) {
        handler.removeCallbacks(batteryCheckRunnable)
        wakeEngine?.stop()
        releaseWakeLock()
        isRunning = false
        AgentEventBus.emit(
            mapOf(
                "type" to "service_state_changed",
                "running" to false,
                "reason" to reason,
            )
        )
        stopSelf()
    }

    private fun notifyWakeDetected(phrase: String) {
        AgentEventBus.emit(
            mapOf(
                "type" to "wake_word_detected",
                "phrase" to phrase,
                "engine" to activeEngineName,
                "timestampMs" to System.currentTimeMillis(),
            )
        )
    }

    private fun startInForegroundSafe() {
        val notification = buildNotification()
        val hasMicPermission = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            val fgsType = if (hasMicPermission) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE or
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            } else {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            }
            try {
                startForeground(NOTIFICATION_ID, notification, fgsType)
            } catch (_: SecurityException) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
                )
            }
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val fgsType = if (hasMicPermission) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            } else {
                0
            }
            startForeground(NOTIFICATION_ID, notification, fgsType)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun buildNotification(): Notification {
        val openAppIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentIntent = PendingIntent.getActivity(
            this,
            0,
            openAppIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val stopIntent = Intent(this, WakeWordService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPendingIntent = PendingIntent.getService(
            this,
            1,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        return builder
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setContentTitle("Own AI চালু আছে")
            .setContentText("স্ক্রিন-অফ ভয়েস গার্ড সক্রিয় ($activeWakePhrase) • ব্যাটারি সেফটি গার্ড অন")
            .setContentIntent(contentIntent)
            .setOngoing(true)
            .addAction(
                Notification.Action.Builder(
                    null,
                    "বন্ধ করুন",
                    stopPendingIntent,
                ).build()
            )
            .build()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Own AI Voice Listener",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Persistent low-power notification while Own AI background listening is enabled."
                setShowBadge(false)
            }
            manager.createNotificationChannel(channel)
        }
    }

    private fun acquirePartialWakeLock() {
        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
        if (wakeLock == null) {
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "OwnAI::WakeWordLock").apply {
                setReferenceCounted(false)
            }
        }
        if (wakeLock?.isHeld == false) {
            wakeLock?.acquire(MAX_WAKELOCK_MS)
        }
    }

    private fun refreshWakeLockIfNeeded() {
        if (wakeLock?.isHeld == false) {
            wakeLock?.acquire(MAX_WAKELOCK_MS)
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        } catch (_: Exception) {
            // Safe release
        }
        wakeLock = null
    }
}
