import 'dart:async';

import 'package:flutter/services.dart';

/// Represents an installed launchable app returned by Kotlin `InstalledAppsHelper`.
class InstalledAppInfo {
  const InstalledAppInfo({
    required this.packageName,
    required this.appName,
    required this.isSystemApp,
    required this.isBlockedByBankingGuard,
    this.blockReason,
    this.isMusicLikely = false,
  });

  final String packageName;
  final String appName;
  final bool isSystemApp;
  final bool isBlockedByBankingGuard;
  final String? blockReason;
  final bool isMusicLikely;

  factory InstalledAppInfo.fromMap(Map<dynamic, dynamic> map) {
    return InstalledAppInfo(
      packageName: (map['packageName'] ?? '').toString(),
      appName: (map['appName'] ?? '').toString(),
      isSystemApp: map['isSystemApp'] == true,
      isBlockedByBankingGuard: map['isBlockedByBankingGuard'] == true,
      blockReason: map['blockReason']?.toString(),
      isMusicLikely: map['isMusicLikely'] == true,
    );
  }
}

/// Thin Dart wrapper over the `com.myagent/native` MethodChannel and
/// `com.myagent/events` EventChannel. Keep method names 1:1 with MainActivity.kt.
class NativeBridge {
  NativeBridge._();

  static const MethodChannel _method = MethodChannel('com.myagent/native');
  static const EventChannel _events = EventChannel('com.myagent/events');

  static Stream<Map<String, dynamic>>? _eventStream;

  static Stream<Map<String, dynamic>> get events {
    _eventStream ??= _events.receiveBroadcastStream().map((dynamic raw) {
      if (raw is Map) {
        return raw.map((k, v) => MapEntry(k.toString(), v));
      }
      return <String, dynamic>{};
    });
    return _eventStream!;
  }

  static Future<Map<String, dynamic>> _invokeMap(
    String method, [
    Map<String, dynamic>? args,
  ]) async {
    try {
      final result = await _method.invokeMethod<dynamic>(method, args);
      if (result is Map) {
        return result.map((k, v) => MapEntry(k.toString(), v));
      }
      return <String, dynamic>{};
    } on MissingPluginException {
      return <String, dynamic>{'error': 'PLATFORM_UNSUPPORTED'};
    } on PlatformException catch (e) {
      return <String, dynamic>{'error': e.message ?? e.code};
    }
  }

  static Future<List<Map<String, dynamic>>> _invokeList(
    String method, [
    Map<String, dynamic>? args,
  ]) async {
    try {
      final result = await _method.invokeMethod<dynamic>(method, args);
      if (result is List) {
        return result
            .whereType<Map>()
            .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
            .toList();
      }
      return <Map<String, dynamic>>[];
    } on MissingPluginException {
      return <Map<String, dynamic>>[];
    } on PlatformException {
      return <Map<String, dynamic>>[];
    }
  }

  // Device & Security
  static Future<Map<String, dynamic>> getDeviceInfo() =>
      _invokeMap('getDeviceInfo');

  static Future<List<InstalledAppInfo>> getInstalledApps() async {
    final list = await _invokeList('getInstalledApps');
    return list.map(InstalledAppInfo.fromMap).toList();
  }

  static Future<Map<String, dynamic>> isPackageBlocked(
    String packageName, {
    String? appName,
  }) =>
      _invokeMap('isPackageBlocked', {
        'packageName': packageName,
        'appName': ?appName,
      });

  static Future<Map<String, dynamic>> containsSensitiveText(String text) =>
      _invokeMap('containsSensitiveText', {'text': text});

  static Future<Map<String, dynamic>> syncAllowlist(List<String> packages) =>
      _invokeMap('syncAllowlist', {'packages': packages});

  // Service & Battery Guard
  static Future<Map<String, dynamic>> startWakeService({
    required String language,
    String wakePhrase = 'Own AI',
  }) =>
      _invokeMap('startWakeService', {
        'language': language,
        'wakePhrase': wakePhrase,
      });

  static Future<Map<String, dynamic>> stopWakeService() =>
      _invokeMap('stopWakeService');

  static Future<Map<String, dynamic>> getServiceStatus() =>
      _invokeMap('getServiceStatus');

  static Future<Map<String, dynamic>> getBatteryGuardStatus() =>
      _invokeMap('getBatteryGuardStatus');

  static Future<Map<String, dynamic>> resetBatteryGuardAfterManualRestart() =>
      _invokeMap('resetBatteryGuardAfterManualRestart');

  static Future<Map<String, dynamic>> requestBatteryOptimizationExemption() =>
      _invokeMap('requestBatteryOptimizationExemption');

  static Future<Map<String, dynamic>> openAppSettings() =>
      _invokeMap('openAppSettings');

  static Future<Map<String, dynamic>> openAccessibilitySettings() =>
      _invokeMap('openAccessibilitySettings');

  static Future<Map<String, dynamic>> openNotificationListenerSettings() =>
      _invokeMap('openNotificationListenerSettings');

  // Call & SMS
  static Future<List<Map<String, dynamic>>> getSmsMessages({
    String? sender,
    String? query,
    int? startMillis,
    int? endMillis,
    int limit = 25,
  }) =>
      _invokeList('getSmsMessages', {
        'sender': ?sender,
        'query': ?query,
        'startMillis': ?startMillis,
        'endMillis': ?endMillis,
        'limit': limit,
      });

  static Future<Map<String, dynamic>> sendSms({
    required String address,
    required String body,
  }) =>
      _invokeMap('sendSms', {'address': address, 'body': body});

  static Future<Map<String, dynamic>> placeCall(String phoneNumber) =>
      _invokeMap('placeCall', {'phoneNumber': phoneNumber});

  static Future<List<Map<String, dynamic>>> getCallLogs({
    bool missedOnly = false,
    int? startMillis,
    int? endMillis,
    int limit = 25,
  }) =>
      _invokeList('getCallLogs', {
        'missedOnly': missedOnly,
        'startMillis': ?startMillis,
        'endMillis': ?endMillis,
        'limit': limit,
      });

  static Future<Map<String, dynamic>> answerCall() => _invokeMap('answerCall');

  static Future<Map<String, dynamic>> endCall() => _invokeMap('endCall');

  // Media & YouTube
  static Future<Map<String, dynamic>> getNowPlaying() =>
      _invokeMap('getNowPlaying');

  static Future<Map<String, dynamic>> sendMediaAction(
    String action, {
    String? packageName,
  }) =>
      _invokeMap('sendMediaAction', {
        'action': action,
        'packageName': ?packageName,
      });

  static Future<Map<String, dynamic>> adjustVolume(
    String direction, {
    int? levelPercent,
  }) =>
      _invokeMap('adjustVolume', {
        'direction': direction,
        'levelPercent': ?levelPercent,
      });

  static Future<Map<String, dynamic>> openYouTubeSearch(String query) =>
      _invokeMap('openYouTubeSearch', {'query': query});

  static Future<Map<String, dynamic>> performAllowedAppAction({
    required String packageName,
    required String action,
    String? text,
  }) =>
      _invokeMap('performAllowedAppAction', {
        'packageName': packageName,
        'action': action,
        'text': ?text,
      });
}
