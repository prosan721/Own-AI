package com.myagent

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

/**
 * Optional NotificationListenerService primarily used to enable
 * [android.media.session.MediaSessionManager.getActiveSessions] for allowed
 * music apps.
 *
 * Security rule: Immediately drops notifications from any banking/UPI/wallet
 * app or containing OTP/PIN/CVV/MPIN/IFSC text. Never stores, logs, or emits
 * notification bodies.
 */
class AgentNotificationListener : NotificationListenerService() {

    companion object {
        @Volatile
        var isConnected: Boolean = false
            private set
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        isConnected = true
    }

    override fun onListenerDisconnected() {
        isConnected = false
        super.onListenerDisconnected()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        val pkg = sbn?.packageName ?: return
        // Hard block: immediately drop banking/UPI/wallet notifications.
        if (BankingBlocker.isPackageBlocked(pkg)) {
            return
        }
        val extras = sbn.notification?.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()
        val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()

        // Hard drop: immediately discard any OTP / PIN / CVV / MPIN / IFSC text.
        if (BankingBlocker.containsSensitiveText(title).sensitive ||
            BankingBlocker.containsSensitiveText(text).sensitive ||
            BankingBlocker.containsSensitiveText(bigText).sensitive
        ) {
            return
        }

        // Only emit metadata hint for allowlisted media apps; never emit notification text.
        if (sbn.notification.category == Notification.CATEGORY_TRANSPORT &&
            BankingBlocker.isAllowed(pkg)
        ) {
            AgentEventBus.emit(
                mapOf(
                    "type" to "media_state_changed",
                    "packageName" to pkg,
                    "title" to title,
                    "isPlaying" to true,
                )
            )
        }
    }
}
