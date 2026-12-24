package com.myagent

import android.accessibilityservice.AccessibilityService
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo

/**
 * Optional Accessibility Service strictly gated by BOTH:
 * 1) Hardcoded [BankingBlocker] (permanently refuses banking/UPI/wallet apps and OTP/PIN screens)
 * 2) User Allowlist ([BankingBlocker.isAllowed])
 *
 * Never stores, logs, or speaks any window text from blocked or sensitive screens.
 */
class AgentAccessibilityService : AccessibilityService() {

    companion object {
        @Volatile
        var instance: AgentAccessibilityService? = null
            private set

        fun isEnabled(): Boolean = instance != null
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        val pkg = event?.packageName?.toString() ?: return
        // Immediately ignore blocked or non-allowlisted packages.
        if (BankingBlocker.isPackageBlocked(pkg) || !BankingBlocker.isAllowed(pkg)) {
            return
        }
        // Inspect only for immediate sensitive-content drop (never stored or logged).
        val joined = event.text?.joinToString(" ") ?: ""
        if (BankingBlocker.containsSensitiveText(joined).sensitive) {
            return
        }
    }

    override fun onInterrupt() {
        // Nothing cached in memory.
    }

    override fun onDestroy() {
        instance = null
        super.onDestroy()
    }

    fun executeSafeAction(packageName: String, action: String, text: String?): Map<String, Any?> {
        if (BankingBlocker.isPackageBlocked(packageName)) {
            return mapOf("ok" to false, "reason" to "BLOCKED_BY_BANKING_GUARD")
        }
        if (!BankingBlocker.isAllowed(packageName)) {
            return mapOf("ok" to false, "reason" to "APP_NOT_IN_ALLOWLIST")
        }

        val root = rootInActiveWindow ?: return mapOf("ok" to false, "reason" to "NO_ACTIVE_WINDOW")
        val activePkg = root.packageName?.toString() ?: ""
        if (BankingBlocker.isPackageBlocked(activePkg) || !BankingBlocker.isAllowed(activePkg)) {
            return mapOf("ok" to false, "reason" to "ACTIVE_WINDOW_NOT_ALLOWED")
        }
        if (windowContainsSensitiveText(root)) {
            return mapOf("ok" to false, "reason" to "BLOCKED_SENSITIVE_SCREEN")
        }

        val targets = when (action.trim().lowercase()) {
            "play" -> listOf("Play", "play")
            "pause" -> listOf("Pause", "pause")
            "next" -> listOf("Next", "Skip", "next video")
            "previous", "prev" -> listOf("Previous", "previous video")
            "skip_ad" -> listOf("Skip Ad", "Skip ads", "Skip")
            "click_text" -> if (!text.isNullOrBlank()) listOf(text.trim()) else emptyList()
            else -> return mapOf("ok" to false, "reason" to "UNSUPPORTED_ACTION")
        }

        for (label in targets) {
            val clicked = clickNodeMatching(root, label)
            if (clicked) {
                return mapOf("ok" to true, "reason" to null)
            }
        }
        return mapOf("ok" to false, "reason" to "CONTROL_NOT_FOUND")
    }

    private fun windowContainsSensitiveText(node: AccessibilityNodeInfo?, depth: Int = 0): Boolean {
        if (node == null || depth > 8) return false
        val t = node.text?.toString()
        val d = node.contentDescription?.toString()
        if (BankingBlocker.containsSensitiveText(t).sensitive ||
            BankingBlocker.containsSensitiveText(d).sensitive
        ) {
            return true
        }
        for (i in 0 until node.childCount.coerceAtMost(20)) {
            if (windowContainsSensitiveText(node.getChild(i), depth + 1)) {
                return true
            }
        }
        return false
    }

    private fun clickNodeMatching(node: AccessibilityNodeInfo?, query: String, depth: Int = 0): Boolean {
        if (node == null || depth > 10) return false
        val q = query.lowercase()
        val label = node.contentDescription?.toString()?.lowercase().orEmpty()
        val text = node.text?.toString()?.lowercase().orEmpty()
        if ((label.contains(q) || text.contains(q)) && node.isClickable) {
            return node.performAction(AccessibilityNodeInfo.ACTION_CLICK)
        }
        for (i in 0 until node.childCount.coerceAtMost(25)) {
            if (clickNodeMatching(node.getChild(i), query, depth + 1)) {
                return true
            }
        }
        return false
    }
}
