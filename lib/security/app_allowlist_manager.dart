import 'package:shared_preferences/shared_preferences.dart';

import '../core/native_bridge.dart';
import 'banking_blocker.dart';

/// Persists the user's explicit non-banking App Allowlist locally and syncs it
/// to the native Kotlin layer (`BankingBlocker.syncAllowlist`).
///
/// Banking/UPI/wallet apps are ALWAYS refused even if passed to [allowApp].
class AppAllowlistManager {
  static const String _prefsKey = 'own_ai_allowed_packages';

  final Set<String> _allowedPackages = <String>{};

  Set<String> get allowedPackages => Set.unmodifiable(_allowedPackages);

  bool isAllowed(String packageName, {String? appLabel}) {
    if (BankingBlocker.isPackageBlocked(packageName, appLabel: appLabel)) {
      return false;
    }
    return _allowedPackages.contains(packageName.trim());
  }

  Future<void> loadAndSync() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_prefsKey) ?? <String>[];
    _allowedPackages
      ..clear()
      ..addAll(saved.where((pkg) => !BankingBlocker.isPackageBlocked(pkg)));
    await NativeBridge.syncAllowlist(_allowedPackages.toList());
  }

  /// Attempts to add [packageName] to the Allowlist.
  /// Returns `false` if permanently blocked by [BankingBlocker].
  Future<bool> allowApp(String packageName, {String? appLabel}) async {
    final clean = packageName.trim();
    if (clean.isEmpty) return false;
    if (BankingBlocker.isPackageBlocked(clean, appLabel: appLabel)) {
      // Also verify native layer denies it (defense in depth).
      _allowedPackages.remove(clean);
      await _persistAndSync();
      return false;
    }
    _allowedPackages.add(clean);
    await _persistAndSync();
    return true;
  }

  Future<void> removeApp(String packageName) async {
    _allowedPackages.remove(packageName.trim());
    await _persistAndSync();
  }

  Future<void> _persistAndSync() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_prefsKey, _allowedPackages.toList()..sort());
    await NativeBridge.syncAllowlist(_allowedPackages.toList());
  }
}
