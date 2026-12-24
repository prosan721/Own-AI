import 'package:permission_handler/permission_handler.dart';

import '../core/native_bridge.dart';
import '../security/banking_blocker.dart';

class SmsEntry {
  const SmsEntry({
    required this.id,
    required this.address,
    required this.body,
    required this.date,
    required this.type,
  });

  final String id;
  final String address;
  final String body;
  final DateTime date;
  final int type;

  factory SmsEntry.fromMap(Map<String, dynamic> map) => SmsEntry(
        id: (map['id'] ?? '').toString(),
        address: (map['address'] ?? '').toString(),
        body: (map['body'] ?? '').toString(),
        date: DateTime.fromMillisecondsSinceEpoch(
          (map['dateMillis'] as num?)?.toInt() ?? 0,
        ),
        type: (map['type'] as num?)?.toInt() ?? 0,
      );
}

class CallLogEntry {
  const CallLogEntry({
    required this.number,
    required this.name,
    required this.type,
    required this.date,
    required this.durationSec,
  });

  final String number;
  final String name;
  final String type;
  final DateTime date;
  final int durationSec;

  factory CallLogEntry.fromMap(Map<String, dynamic> map) => CallLogEntry(
        number: (map['number'] ?? '').toString(),
        name: (map['name'] ?? '').toString(),
        type: (map['type'] ?? 'other').toString(),
        date: DateTime.fromMillisecondsSinceEpoch(
          (map['dateMillis'] as num?)?.toInt() ?? 0,
        ),
        durationSec: (map['durationSec'] as num?)?.toInt() ?? 0,
      );
}

/// Call & SMS service bridging to `CallSmsHandler.kt` with runtime permission
/// checks and sensitive-text filtering.
class CallSmsService {
  Future<bool> ensureSmsReadPermission() async {
    final status = await Permission.sms.request();
    return status.isGranted;
  }

  Future<bool> ensurePhonePermissions() async {
    final statuses = await [
      Permission.phone,
      Permission.contacts,
    ].request();
    return statuses[Permission.phone]?.isGranted == true;
  }

  Future<List<SmsEntry>> getTodaySms({int limit = 20}) async {
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);
    return searchSms(startDate: startOfDay, endDate: now, limit: limit);
  }

  Future<List<SmsEntry>> searchSms({
    String? sender,
    String? query,
    DateTime? startDate,
    DateTime? endDate,
    int limit = 25,
  }) async {
    final raw = await NativeBridge.getSmsMessages(
      sender: sender,
      query: query,
      startMillis: startDate?.millisecondsSinceEpoch,
      endMillis: endDate?.millisecondsSinceEpoch,
      limit: limit,
    );
    // Double-check on Dart side too (defense in depth).
    return raw
        .map(SmsEntry.fromMap)
        .where((s) => !BankingBlocker.containsSensitiveText(s.body).sensitive)
        .toList();
  }

  /// Sends an SMS (caller/router MUST obtain explicit user confirmation first).
  Future<Map<String, dynamic>> sendSms({
    required String address,
    required String body,
  }) async {
    if (BankingBlocker.containsSensitiveText(body).sensitive) {
      return {'sent': false, 'reason': 'BLOCKED_SENSITIVE_CONTENT'};
    }
    return NativeBridge.sendSms(address: address, body: body);
  }

  Future<Map<String, dynamic>> placeCall(String phoneNumber) {
    return NativeBridge.placeCall(phoneNumber);
  }

  Future<List<CallLogEntry>> getCallLogs({
    bool missedOnly = false,
    DateTime? startDate,
    DateTime? endDate,
    int limit = 20,
  }) async {
    final raw = await NativeBridge.getCallLogs(
      missedOnly: missedOnly,
      startMillis: startDate?.millisecondsSinceEpoch,
      endMillis: endDate?.millisecondsSinceEpoch,
      limit: limit,
    );
    return raw.map(CallLogEntry.fromMap).toList();
  }

  Future<Map<String, dynamic>> answerCall() => NativeBridge.answerCall();

  Future<Map<String, dynamic>> endCall() => NativeBridge.endCall();
}
