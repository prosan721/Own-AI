package com.myagent

import java.util.Collections
import java.util.concurrent.ConcurrentHashMap
import java.util.regex.Pattern

/**
 * OS-level hardcoded Banking / UPI / Wallet / Finance & OTP/PIN blocker.
 *
 * Enforced independently on the native Android layer even if Dart UI checks
 * are bypassed. Never logs sensitive matched content.
 */
object BankingBlocker {

    data class BlockResult(val blocked: Boolean, val reason: String?)
    data class SensitiveResult(val sensitive: Boolean, val matchedCategory: String?)

    // Major Indian & global banking / UPI / wallet / payment packages.
    val blockedPackages: Set<String> = Collections.unmodifiableSet(
        setOf(
            "com.google.android.apps.nbu.paisa.user", // Google Pay (Tez)
            "com.google.android.apps.walletnfcrel",   // Google Wallet
            "com.phonepe.app",                        // PhonePe
            "com.phonepe.app.business",               // PhonePe Business
            "net.one97.paytm",                        // Paytm
            "com.paytm.business",                     // Paytm Business
            "in.org.npci.upiapp",                     // BHIM UPI
            "com.sbi.lotusintouch",                   // YONO SBI
            "com.sbi.SBIFreedomPlus",                 // YONO Lite SBI
            "com.sbi.upi",                            // BHIM SBI Pay
            "com.snapwork.hdfc",                      // HDFC Bank MobileBanking
            "com.hdfcbank.payzapp",                   // PayZapp
            "com.csam.icici.bank.imobile",            // ICICI iMobile Pay
            "com.axis.mobile",                        // Axis Mobile
            "com.msf.kbank.mobile",                   // Kotak Mobile Banking
            "com.kotak.bank.mobile",                  // Kotak 811 / Mobile
            "com.dreamplug.androidapp",               // CRED
            "in.amazon.mShop.android.shopping",       // Amazon (houses Amazon Pay)
            "com.amazon.mShop.android.shopping",      // Amazon Global (houses Amazon Pay)
            "com.amazon.mpay",                        // Amazon Pay
            "in.amazon.amazonpay",                    // Amazon Pay
            "com.mobikwik_new",                       // MobiKwik
            "com.freecharge.android",                 // Freecharge
            "com.bharatpe.app",                       // BharatPe
            "com.postpe.app",                         // PostPe
            "com.naviapp",                            // Navi UPI/Loan
            "com.groww.android",                      // Groww
            "com.zerodha.kite3",                      // Zerodha Kite
            "com.nextbillion.groww",                  // Groww
            "com.bankofbaroda.mconnect",              // Bob World
            "com.Version1",                           // PNB One
            "com.canarabank.mobility",                // Canara ai1
            "com.infrasoft.uboi",                     // Union Vyom
            "com.icicibank.pockets",                  // ICICI Pockets
            "com.indusind.indusmobile",               // IndusMobile
            "com.idfcfirstbank.optimus",              // IDFC First Bank
            "com.fedmobile",                          // FedMobile
            "com.yesbank.yesmobile",                  // YES Mobile
            "com.paypal.android.p2pmobile",           // PayPal
            "com.razorpay.payments",                  // Razorpay
            "com.airtel.paymentsbank",                // Airtel Payments Bank
            "com.myairtelapp",                        // Airtel Thanks (includes Payments Bank/UPI)
            "com.jio.myjio",                          // Jio (includes JioFinance/UPI)
            "com.whatsapp.w4b",                       // Note: keep normal WhatsApp controllable only if allowlisted; block business pay? Actually handled carefully below
        )
    )

    // Remove WhatsApp Business from hard package block only if desired; keep all pure finance blocked.
    private val effectiveBlockedPackages: Set<String> = blockedPackages - setOf("com.whatsapp.w4b")

    private val keywordTokens: List<String> = listOf(
        "bank",
        "upi",
        "pay",
        "wallet",
        "netbank",
        "netbanking",
        "finance",
        "yono",
        "loan",
        "paisa",
        "cred",
        "paytm",
        "phonepe",
        "bhim",
        "gpay",
        "bhimupi",
        "imobile",
        "payzapp",
        "mobikwik",
        "freecharge",
        "bharatpe",
        "razorpay",
        "neft",
        "rtgs",
        "imps",
        "demat",
        "mutualfund",
        "creditcard",
        "debitcard",
    )

    // Word/segment boundary regex to avoid false positives like "display", "playback", or "layout".
    private val tokenSplitRegex = Pattern.compile("[._\\-\\s/]+")

    private val sensitivePhrases: List<Pair<String, String>> = listOf(
        "upi pin" to "UPI_PIN",
        "enter pin" to "PIN_PROMPT",
        "enter your pin" to "PIN_PROMPT",
        "mpin" to "MPIN",
        "m-pin" to "MPIN",
        "atm pin" to "ATM_PIN",
        "card pin" to "CARD_PIN",
        "one time password" to "OTP",
        "one-time password" to "OTP",
        "verification code" to "OTP",
        "security code" to "CVV",
        "account password" to "PASSWORD",
        "netbanking password" to "PASSWORD",
        "transaction password" to "PASSWORD",
        "login password" to "PASSWORD",
        "ifsc" to "IFSC",
        "cvv" to "CVV",
        "cvc" to "CVV",
        "otp" to "OTP",
    )

    private val otpBoundaryRegex = Pattern.compile("\\b(otp|cvv|cvc|mpin|ifsc)\\b", Pattern.CASE_INSENSITIVE)
    private val ifscCodeRegex = Pattern.compile("\\b[A-Z]{4}0[A-Z0-9]{6}\\b")

    private val allowedPackages: MutableSet<String> = ConcurrentHashMap.newKeySet()

    fun checkPackage(packageName: String?, appLabel: String? = null): BlockResult {
        val pkg = packageName?.trim()?.lowercase() ?: return BlockResult(false, null)
        if (pkg.isEmpty() || pkg == "com.myagent") {
            return BlockResult(false, null)
        }

        if (effectiveBlockedPackages.any { it.equals(pkg, ignoreCase = true) }) {
            return BlockResult(true, "Hardcoded banking/UPI/wallet package block")
        }

        // Check exact phrase hints in label (e.g., "Amazon Pay", "HDFC Bank").
        val normalizedLabel = appLabel?.trim()?.lowercase() ?: ""
        if (normalizedLabel.contains("amazon pay") ||
            normalizedLabel.contains("google pay") ||
            normalizedLabel.contains("apple pay") ||
            normalizedLabel.contains("samsung pay") ||
            normalizedLabel.contains("mi pay")
        ) {
            return BlockResult(true, "Payment/Wallet label blocked")
        }

        val tokens = HashSet<String>()
        tokens.addAll(tokenSplitRegex.split(pkg).filter { it.isNotEmpty() })
        if (normalizedLabel.isNotEmpty()) {
            tokens.addAll(tokenSplitRegex.split(normalizedLabel).filter { it.isNotEmpty() })
        }

        for (keyword in keywordTokens) {
            if (tokens.contains(keyword)) {
                return BlockResult(true, "Finance keyword blocked: $keyword")
            }
            // Catch concatenated financial terms in package or app label (e.g. "hdfcbank", "axispay", "netbanking").
            if (keyword.length >= 4 && (pkg.contains(keyword) || normalizedLabel.contains(keyword))) {
                return BlockResult(true, "Finance term blocked: $keyword")
            }
        }

        return BlockResult(false, null)
    }

    fun isPackageBlocked(packageName: String?, appLabel: String? = null): Boolean {
        return checkPackage(packageName, appLabel).blocked
    }

    fun containsSensitiveText(text: String?): SensitiveResult {
        if (text.isNullOrBlank()) return SensitiveResult(false, null)
        val lower = text.lowercase()

        for ((phrase, category) in sensitivePhrases) {
            if (phrase.length <= 4) {
                if (otpBoundaryRegex.matcher(lower).find()) {
                    return SensitiveResult(true, category)
                }
            } else if (lower.contains(phrase)) {
                return SensitiveResult(true, category)
            }
        }

        if (ifscCodeRegex.matcher(text).find()) {
            return SensitiveResult(true, "IFSC")
        }

        return SensitiveResult(false, null)
    }

    fun syncAllowlist(packages: Collection<String>): List<String> {
        val rejected = mutableListOf<String>()
        val accepted = mutableSetOf<String>()
        for (raw in packages) {
            val pkg = raw.trim()
            if (pkg.isEmpty()) continue
            if (isPackageBlocked(pkg)) {
                rejected.add(pkg)
            } else {
                accepted.add(pkg)
            }
        }
        allowedPackages.clear()
        allowedPackages.addAll(accepted)
        return rejected
    }

    fun isAllowed(packageName: String?): Boolean {
        val pkg = packageName?.trim() ?: return false
        if (pkg.isEmpty() || isPackageBlocked(pkg)) return false
        return allowedPackages.contains(pkg)
    }

    fun getAllowedPackages(): Set<String> = Collections.unmodifiableSet(HashSet(allowedPackages))
}
