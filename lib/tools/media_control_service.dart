import '../core/native_bridge.dart';
import '../security/app_allowlist_manager.dart';
import '../security/banking_blocker.dart';

/// Media & YouTube controller respecting User Allowlist + BankingBlocker.
class MediaControlService {
  MediaControlService(this.allowlistManager);

  final AppAllowlistManager allowlistManager;

  static const String youtubePackage = 'com.google.android.youtube';

  Future<Map<String, dynamic>> getNowPlaying() => NativeBridge.getNowPlaying();

  Future<Map<String, dynamic>> sendMediaAction(
    String action, {
    String? packageName,
  }) async {
    if (packageName != null && packageName.isNotEmpty) {
      if (BankingBlocker.isPackageBlocked(packageName)) {
        return {'ok': false, 'reason': 'BLOCKED_BY_BANKING_GUARD'};
      }
      if (!allowlistManager.isAllowed(packageName)) {
        return {'ok': false, 'reason': 'APP_NOT_IN_ALLOWLIST'};
      }
    }
    return NativeBridge.sendMediaAction(action, packageName: packageName);
  }

  Future<Map<String, dynamic>> adjustVolume(
    String direction, {
    int? levelPercent,
  }) {
    return NativeBridge.adjustVolume(direction, levelPercent: levelPercent);
  }

  Future<Map<String, dynamic>> openYouTubeSearch(String query) {
    return NativeBridge.openYouTubeSearch(query);
  }

  /// Optional Accessibility control gated strictly by BOTH Allowlist and
  /// hardcoded BankingBlocker.
  Future<Map<String, dynamic>> youtubeAccessibilityAction(String action) async {
    if (BankingBlocker.isPackageBlocked(youtubePackage)) {
      return {'ok': false, 'reason': 'BLOCKED_BY_BANKING_GUARD'};
    }
    if (!allowlistManager.isAllowed(youtubePackage)) {
      return {'ok': false, 'reason': 'YOUTUBE_NOT_IN_ALLOWLIST'};
    }
    return NativeBridge.performAllowedAppAction(
      packageName: youtubePackage,
      action: action,
    );
  }
}
