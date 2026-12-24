package com.myagent

import android.Manifest
import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Thread-safe event broadcaster bridging native events (wake word, battery
 * kill-switch, service state, thermal changes) to Flutter via EventChannel.
 */
object AgentEventBus {
    private val mainHandler = Handler(Looper.getMainLooper())
    @Volatile
    private var sink: EventChannel.EventSink? = null

    fun attach(eventSink: EventChannel.EventSink?) {
        sink = eventSink
    }

    fun emit(event: Map<String, Any?>) {
        mainHandler.post {
            try {
                sink?.success(event)
            } catch (_: Exception) {
                // Ignore if Dart listener detached during teardown.
            }
        }
    }
}

class MainActivity : FlutterActivity() {

    companion object {
        const val METHOD_CHANNEL = "com.myagent/native"
        const val EVENT_CHANNEL = "com.myagent/events"
    }

    private var thermalListener: Any? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    AgentEventBus.attach(events)
                }

                override fun onCancel(arguments: Any?) {
                    AgentEventBus.attach(null)
                }
            })

        registerThermalListener()

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                handleMethodCall(call, result)
            }
    }

    override fun onDestroy() {
        unregisterThermalListener()
        AgentEventBus.attach(null)
        super.onDestroy()
    }

    private fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val guard = BatteryGuard(applicationContext)
        try {
            when (call.method) {
                "getDeviceInfo" -> result.success(collectDeviceInfo())

                "getInstalledApps" -> result.success(InstalledAppsHelper.getInstalledApps(applicationContext))

                "isPackageBlocked" -> {
                    val pkg = call.argument<String>("packageName")
                    val appName = call.argument<String>("appName")
                    val check = BankingBlocker.checkPackage(pkg, appName)
                    result.success(mapOf("blocked" to check.blocked, "reason" to check.reason))
                }

                "containsSensitiveText" -> {
                    val text = call.argument<String>("text")
                    val check = BankingBlocker.containsSensitiveText(text)
                    result.success(
                        mapOf(
                            "sensitive" to check.sensitive,
                            "matchedCategory" to check.matchedCategory,
                        )
                    )
                }

                "syncAllowlist" -> {
                    val list = call.argument<List<String>>("packages") ?: emptyList()
                    val rejected = BankingBlocker.syncAllowlist(list)
                    result.success(
                        mapOf(
                            "allowedCount" to BankingBlocker.getAllowedPackages().size,
                            "rejectedBlockedPackages" to rejected,
                        )
                    )
                }

                "startWakeService" -> {
                    val language = call.argument<String>("language") ?: "bn-IN"
                    val wakePhrase = call.argument<String>("wakePhrase") ?: "Own AI"
                    result.success(WakeWordService.startService(applicationContext, language, wakePhrase))
                }

                "stopWakeService" -> {
                    WakeWordService.stopService(applicationContext)
                    result.success(mapOf("stopped" to true))
                }

                "getServiceStatus" -> result.success(collectServiceStatus())

                "getBatteryGuardStatus" -> result.success(guard.getStatusMap())

                "resetBatteryGuardAfterManualRestart" -> {
                    guard.resetAfterManualRestart()
                    result.success(mapOf("reset" to true))
                }

                "requestBatteryOptimizationExemption" -> result.success(openBatteryOptimizationPrompt())

                "openAppSettings" -> result.success(openApplicationDetailsSettings())

                "openAccessibilitySettings" -> result.success(openSystemIntent(Settings.ACTION_ACCESSIBILITY_SETTINGS))

                "openNotificationListenerSettings" -> result.success(
                    openSystemIntent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                )

                "getSmsMessages" -> {
                    val sender = call.argument<String>("sender")
                    val query = call.argument<String>("query")
                    val startMillis = call.argument<Number>("startMillis")?.toLong()
                    val endMillis = call.argument<Number>("endMillis")?.toLong()
                    val limit = call.argument<Int>("limit") ?: 25
                    result.success(
                        CallSmsHandler.getSmsMessages(
                            applicationContext,
                            sender,
                            query,
                            startMillis,
                            endMillis,
                            limit,
                        )
                    )
                }

                "sendSms" -> {
                    val address = call.argument<String>("address") ?: ""
                    val body = call.argument<String>("body") ?: ""
                    result.success(CallSmsHandler.sendSms(applicationContext, address, body))
                }

                "placeCall" -> {
                    val phoneNumber = call.argument<String>("phoneNumber") ?: ""
                    result.success(CallSmsHandler.placeCall(applicationContext, phoneNumber))
                }

                "getCallLogs" -> {
                    val missedOnly = call.argument<Boolean>("missedOnly") ?: false
                    val startMillis = call.argument<Number>("startMillis")?.toLong()
                    val endMillis = call.argument<Number>("endMillis")?.toLong()
                    val limit = call.argument<Int>("limit") ?: 25
                    result.success(
                        CallSmsHandler.getCallLogs(
                            applicationContext,
                            missedOnly,
                            startMillis,
                            endMillis,
                            limit,
                        )
                    )
                }

                "answerCall" -> result.success(CallSmsHandler.answerCall(applicationContext))

                "endCall" -> result.success(CallSmsHandler.endCall(applicationContext))

                "getNowPlaying" -> result.success(MediaAppHandler.getNowPlaying(applicationContext))

                "sendMediaAction" -> {
                    val action = call.argument<String>("action") ?: ""
                    val pkg = call.argument<String>("packageName")
                    result.success(MediaAppHandler.sendMediaAction(applicationContext, action, pkg))
                }

                "adjustVolume" -> {
                    val direction = call.argument<String>("direction") ?: "up"
                    val levelPercent = call.argument<Int>("levelPercent")
                    result.success(MediaAppHandler.adjustVolume(applicationContext, direction, levelPercent))
                }

                "openYouTubeSearch" -> {
                    val query = call.argument<String>("query") ?: ""
                    result.success(MediaAppHandler.openYouTubeSearch(applicationContext, query))
                }

                "performAllowedAppAction" -> {
                    val pkg = call.argument<String>("packageName") ?: ""
                    val action = call.argument<String>("action") ?: ""
                    val text = call.argument<String>("text")
                    result.success(MediaAppHandler.performAllowedAppAction(applicationContext, pkg, action, text))
                }

                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("NATIVE_ERROR", e.message ?: "Unexpected native error", null)
        }
    }

    private fun collectDeviceInfo(): Map<String, Any?> {
        val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val memInfo = ActivityManager.MemoryInfo()
        am.getMemoryInfo(memInfo)
        val totalRamMb = (memInfo.totalMem / (1024L * 1024L)).toInt()

        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        val thermalStatus = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            pm.currentThermalStatus
        } else {
            0
        }
        val abis = Build.SUPPORTED_ABIS?.toList() ?: listOf("unknown")

        return mapOf(
            "totalRamMb" to totalRamMb,
            "cpuCores" to Runtime.getRuntime().availableProcessors(),
            "supportedAbis" to abis,
            "primaryAbi" to (abis.firstOrNull() ?: "unknown"),
            "thermalStatus" to thermalStatus,
            "thermalLabel" to thermalLabel(thermalStatus),
            "isBatterySaverOn" to pm.isPowerSaveMode,
            "androidSdkInt" to Build.VERSION.SDK_INT,
            "manufacturer" to (Build.MANUFACTURER ?: ""),
            "model" to (Build.MODEL ?: ""),
        )
    }

    private fun collectServiceStatus(): Map<String, Any?> {
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        val hasMic = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
        val batteryIgnored = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            pm.isIgnoringBatteryOptimizations(packageName)
        } else {
            true
        }
        val enabledListeners = Settings.Secure.getString(
            contentResolver,
            "enabled_notification_listeners",
        ).orEmpty()
        val notifEnabled = AgentNotificationListener.isConnected || enabledListeners.contains(packageName)

        return mapOf(
            "running" to WakeWordService.isRunning,
            "wakeEngineName" to WakeWordService.activeEngineName,
            "activeLanguage" to WakeWordService.activeLanguage,
            "wakePhrase" to WakeWordService.activeWakePhrase,
            "micPermissionGranted" to hasMic,
            "batteryOptimizationIgnored" to batteryIgnored,
            "accessibilityEnabled" to AgentAccessibilityService.isEnabled(),
            "notificationListenerEnabled" to notifEnabled,
            "restrictedSettingsHintNeeded" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU),
        )
    }

    private fun openBatteryOptimizationPrompt(): Map<String, Any?> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            return mapOf("opened" to false, "alreadyIgnored" to true)
        }
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        if (pm.isIgnoringBatteryOptimizations(packageName)) {
            return mapOf("opened" to false, "alreadyIgnored" to true)
        }
        return try {
            val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                data = Uri.parse("package:$packageName")
            }
            startActivity(intent)
            mapOf("opened" to true, "alreadyIgnored" to false)
        } catch (_: Exception) {
            val fallback = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
            startActivity(fallback)
            mapOf("opened" to true, "alreadyIgnored" to false)
        }
    }

    private fun openApplicationDetailsSettings(): Map<String, Any?> {
        return try {
            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.parse("package:$packageName")
            }
            startActivity(intent)
            mapOf("opened" to true)
        } catch (_: Exception) {
            mapOf("opened" to false)
        }
    }

    private fun openSystemIntent(action: String): Map<String, Any?> {
        return try {
            startActivity(Intent(action))
            mapOf("opened" to true)
        } catch (_: Exception) {
            mapOf("opened" to false)
        }
    }

    private fun thermalLabel(status: Int): String {
        return when (status) {
            0 -> "none"
            1 -> "light"
            2 -> "moderate"
            3 -> "severe"
            4 -> "critical"
            5 -> "emergency"
            6 -> "shutdown"
            else -> "unknown"
        }
    }

    private fun registerThermalListener() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
            val listener = PowerManager.OnThermalStatusChangedListener { status ->
                AgentEventBus.emit(
                    mapOf(
                        "type" to "thermal_state_changed",
                        "thermalStatus" to status,
                        "thermalLabel" to thermalLabel(status),
                    )
                )
            }
            thermalListener = listener
            pm.addThermalStatusListener(listener)
        }
    }

    private fun unregisterThermalListener() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val listener = thermalListener as? PowerManager.OnThermalStatusChangedListener ?: return
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
            pm?.removeThermalStatusListener(listener)
            thermalListener = null
        }
    }
}
