package com.myagent

import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.os.Build

/**
 * Lists installed launchable applications directly via PackageManager
 * without fragile community plugins. Evaluates BankingBlocker for every app.
 */
object InstalledAppsHelper {

    private val musicPackageHints = listOf(
        "spotify",
        "music",
        "gaana",
        "jiosaavn",
        "saavn",
        "wynk",
        "hungama",
        "soundcloud",
        "vimeo",
        "youtube",
        "deezer",
        "tidal",
        "vlc",
        "mxplayer",
        "poweramp",
        "audify",
    )

    fun getInstalledApps(context: Context): List<Map<String, Any?>> {
        val pm = context.packageManager
        val mainIntent = Intent(Intent.ACTION_MAIN, null).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }

        val resolved = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.queryIntentActivities(mainIntent, PackageManager.ResolveInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            pm.queryIntentActivities(mainIntent, 0)
        }

        val musicPackages = queryMusicPackages(pm)
        val seen = HashSet<String>()
        val result = mutableListOf<Map<String, Any?>>()

        for (info in resolved) {
            val activityInfo = info.activityInfo ?: continue
            val pkg = activityInfo.packageName ?: continue
            if (pkg == context.packageName || !seen.add(pkg)) continue

            val appLabel = try {
                info.loadLabel(pm)?.toString()?.trim().orEmpty().ifEmpty { pkg }
            } catch (_: Exception) {
                pkg
            }

            val isSystem = try {
                val appInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    pm.getApplicationInfo(pkg, PackageManager.ApplicationInfoFlags.of(0))
                } else {
                    @Suppress("DEPRECATION")
                    pm.getApplicationInfo(pkg, 0)
                }
                (appInfo.flags and ApplicationInfo.FLAG_SYSTEM) != 0
            } catch (_: Exception) {
                false
            }

            val blockCheck = BankingBlocker.checkPackage(pkg, appLabel)
            val lowerPkg = pkg.lowercase()
            val lowerLabel = appLabel.lowercase()
            val isMusicLikely = musicPackages.contains(pkg) ||
                musicPackageHints.any { lowerPkg.contains(it) || lowerLabel.contains(it) }

            result.add(
                mapOf(
                    "packageName" to pkg,
                    "appName" to appLabel,
                    "isSystemApp" to isSystem,
                    "isBlockedByBankingGuard" to blockCheck.blocked,
                    "blockReason" to blockCheck.reason,
                    "isMusicLikely" to isMusicLikely,
                )
            )
        }

        result.sortWith(
            compareBy<Map<String, Any?>> { it["isBlockedByBankingGuard"] == true }
                .thenBy { (it["appName"] as? String ?: "").lowercase() }
        )
        return result
    }

    private fun queryMusicPackages(pm: PackageManager): Set<String> {
        val packages = HashSet<String>()
        val musicIntent = Intent(Intent.ACTION_MAIN).apply {
            addCategory(Intent.CATEGORY_APP_MUSIC)
        }
        val list = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.queryIntentActivities(musicIntent, PackageManager.ResolveInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            pm.queryIntentActivities(musicIntent, 0)
        }
        for (item in list) {
            item.activityInfo?.packageName?.let { packages.add(it) }
        }
        return packages
    }
}
