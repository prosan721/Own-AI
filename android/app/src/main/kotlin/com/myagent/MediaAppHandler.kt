package com.myagent

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.net.Uri
import android.os.SystemClock
import android.view.KeyEvent

/**
 * Controls allowed music apps via MediaSession / MediaController & AudioManager,
 * YouTube search/open via Intents/deep links, and optional Accessibility actions
 * strictly gated by User Allowlist AND BankingBlocker.
 */
object MediaAppHandler {

    private const val YOUTUBE_PKG = "com.google.android.youtube"

    private fun getActiveAllowedController(context: Context, targetPackage: String? = null): Pair<MediaController?, String?> {
        val manager = context.getSystemService(Context.MEDIA_SESSION_SERVICE) as? MediaSessionManager
            ?: return Pair(null, "MEDIA_SESSION_UNAVAILABLE")
        val listenerComponent = ComponentName(context, AgentNotificationListener::class.java)

        val controllers = try {
            manager.getActiveSessions(listenerComponent)
        } catch (_: SecurityException) {
            return Pair(null, "NOTIFICATION_LISTENER_REQUIRED")
        } catch (_: Exception) {
            return Pair(null, "MEDIA_SESSION_ERROR")
        }

        if (controllers.isEmpty()) {
            return Pair(null, "NO_ACTIVE_MEDIA_SESSION")
        }

        for (controller in controllers) {
            val pkg = controller.packageName ?: continue
            if (targetPackage != null && pkg != targetPackage) continue
            if (BankingBlocker.isPackageBlocked(pkg)) {
                if (targetPackage != null) {
                    return Pair(null, "BLOCKED_BY_BANKING_GUARD")
                }
                continue
            }
            if (!BankingBlocker.isAllowed(pkg)) {
                if (targetPackage != null) {
                    return Pair(null, "APP_NOT_IN_ALLOWLIST")
                }
                continue
            }
            return Pair(controller, null)
        }
        return Pair(null, if (targetPackage != null) "TARGET_SESSION_NOT_FOUND" else "NO_ALLOWED_ACTIVE_MEDIA")
    }

    fun getNowPlaying(context: Context): Map<String, Any?> {
        val (controller, error) = getActiveAllowedController(context)
        if (controller == null) {
            val blocked = error == "BLOCKED_BY_BANKING_GUARD"
            return mapOf(
                "available" to false,
                "packageName" to null,
                "title" to null,
                "artist" to null,
                "album" to null,
                "isPlaying" to false,
                "blocked" to blocked,
                "reason" to error,
            )
        }

        val metadata = controller.metadata
        val title = metadata?.getString(MediaMetadata.METADATA_KEY_TITLE)
        val artist = metadata?.getString(MediaMetadata.METADATA_KEY_ARTIST)
        val album = metadata?.getString(MediaMetadata.METADATA_KEY_ALBUM)
        val isPlaying = controller.playbackState?.state == PlaybackState.STATE_PLAYING

        // Extra defense: never speak/return text matching sensitive OTP/PIN keywords.
        val safeTitle = if (BankingBlocker.containsSensitiveText(title).sensitive) null else title
        val safeArtist = if (BankingBlocker.containsSensitiveText(artist).sensitive) null else artist

        return mapOf(
            "available" to true,
            "packageName" to controller.packageName,
            "title" to safeTitle,
            "artist" to safeArtist,
            "album" to album,
            "isPlaying" to isPlaying,
            "blocked" to false,
            "reason" to null,
        )
    }

    fun sendMediaAction(context: Context, action: String, packageName: String?): Map<String, Any?> {
        if (!packageName.isNullOrBlank()) {
            if (BankingBlocker.isPackageBlocked(packageName)) {
                return mapOf("ok" to false, "reason" to "BLOCKED_BY_BANKING_GUARD")
            }
            if (!BankingBlocker.isAllowed(packageName)) {
                return mapOf("ok" to false, "reason" to "APP_NOT_IN_ALLOWLIST")
            }
        }

        val normalized = action.trim().lowercase()
        val (controller, _) = getActiveAllowedController(context, packageName)
        if (controller != null) {
            val controls = controller.transportControls
            return when (normalized) {
                "play" -> {
                    controls.play()
                    mapOf("ok" to true, "reason" to null)
                }
                "pause" -> {
                    controls.pause()
                    mapOf("ok" to true, "reason" to null)
                }
                "toggle" -> {
                    if (controller.playbackState?.state == PlaybackState.STATE_PLAYING) {
                        controls.pause()
                    } else {
                        controls.play()
                    }
                    mapOf("ok" to true, "reason" to null)
                }
                "next" -> {
                    controls.skipToNext()
                    mapOf("ok" to true, "reason" to null)
                }
                "previous", "prev" -> {
                    controls.skipToPrevious()
                    mapOf("ok" to true, "reason" to null)
                }
                "stop" -> {
                    controls.stop()
                    mapOf("ok" to true, "reason" to null)
                }
                else -> mapOf("ok" to false, "reason" to "UNKNOWN_MEDIA_ACTION")
            }
        }

        // Fallback via AudioManager media key events (works even without Notification Listener).
        val keyCode = when (normalized) {
            "play" -> KeyEvent.KEYCODE_MEDIA_PLAY
            "pause" -> KeyEvent.KEYCODE_MEDIA_PAUSE
            "toggle" -> KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE
            "next" -> KeyEvent.KEYCODE_MEDIA_NEXT
            "previous", "prev" -> KeyEvent.KEYCODE_MEDIA_PREVIOUS
            "stop" -> KeyEvent.KEYCODE_MEDIA_STOP
            else -> return mapOf("ok" to false, "reason" to "UNKNOWN_MEDIA_ACTION")
        }

        val audio = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            ?: return mapOf("ok" to false, "reason" to "AUDIO_MANAGER_UNAVAILABLE")
        val now = SystemClock.uptimeMillis()
        audio.dispatchMediaKeyEvent(KeyEvent(now, now, KeyEvent.ACTION_DOWN, keyCode, 0))
        audio.dispatchMediaKeyEvent(KeyEvent(now, now, KeyEvent.ACTION_UP, keyCode, 0))
        return mapOf("ok" to true, "reason" to "DISPATCHED_MEDIA_KEY_FALLBACK")
    }

    fun adjustVolume(context: Context, direction: String, levelPercent: Int?): Map<String, Any?> {
        val audio = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            ?: return mapOf("ok" to false, "currentPercent" to 0)
        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)

        when (direction.trim().lowercase()) {
            "up" -> audio.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_RAISE, 0)
            "down" -> audio.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_LOWER, 0)
            "mute" -> audio.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_MUTE, 0)
            "unmute" -> audio.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_UNMUTE, 0)
            "set" -> {
                val pct = (levelPercent ?: 50).coerceIn(0, 100)
                val target = ((pct / 100.0) * max).toInt().coerceIn(0, max)
                audio.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0)
            }
            else -> return mapOf("ok" to false, "currentPercent" to ((audio.getStreamVolume(AudioManager.STREAM_MUSIC) * 100) / max))
        }

        val current = ((audio.getStreamVolume(AudioManager.STREAM_MUSIC) * 100) / max).coerceIn(0, 100)
        return mapOf("ok" to true, "currentPercent" to current)
    }

    fun openYouTubeSearch(context: Context, query: String): Map<String, Any?> {
        if (BankingBlocker.isPackageBlocked(YOUTUBE_PKG)) {
            return mapOf("ok" to false, "reason" to "BLOCKED_BY_BANKING_GUARD")
        }
        val cleanQuery = query.trim()
        if (cleanQuery.isEmpty()) {
            return mapOf("ok" to false, "reason" to "EMPTY_QUERY")
        }

        val encoded = Uri.encode(cleanQuery)
        val webUri = Uri.parse("https://www.youtube.com/results?search_query=$encoded")
        return try {
            val ytIntent = Intent(Intent.ACTION_VIEW, webUri).apply {
                setPackage(YOUTUBE_PKG)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            if (ytIntent.resolveActivity(context.packageManager) != null) {
                context.startActivity(ytIntent)
            } else {
                val fallback = Intent(Intent.ACTION_VIEW, webUri).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(fallback)
            }
            mapOf("ok" to true, "reason" to null)
        } catch (e: Exception) {
            mapOf("ok" to false, "reason" to (e.message ?: "YOUTUBE_OPEN_FAILED"))
        }
    }

    fun performAllowedAppAction(
        context: Context,
        packageName: String,
        action: String,
        text: String?,
    ): Map<String, Any?> {
        val pkg = packageName.trim()
        if (BankingBlocker.isPackageBlocked(pkg)) {
            return mapOf("ok" to false, "reason" to "BLOCKED_BY_BANKING_GUARD")
        }
        if (!BankingBlocker.isAllowed(pkg)) {
            return mapOf("ok" to false, "reason" to "APP_NOT_IN_ALLOWLIST")
        }

        if (action == "open") {
            val launch = context.packageManager.getLaunchIntentForPackage(pkg)
                ?: return mapOf("ok" to false, "reason" to "APP_NOT_LAUNCHABLE")
            launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(launch)
            return mapOf("ok" to true, "reason" to null)
        }

        val service = AgentAccessibilityService.instance
            ?: return mapOf("ok" to false, "reason" to "ACCESSIBILITY_SERVICE_DISABLED")

        return service.executeSafeAction(pkg, action, text)
    }
}
