/// Single battery reading taken while the background service is active.
class BatterySample {
  const BatterySample({
    required this.timestamp,
    required this.percent,
    required this.isCharging,
  });

  final DateTime timestamp;
  final int percent;
  final bool isCharging;
}

/// Snapshot of the BatteryGuard rolling 24-hour 40% safety kill-switch.
class BatteryGuardSnapshot {
  const BatteryGuardSnapshot({
    required this.rollingDropPercent,
    required this.thresholdPercent,
    required this.activeMicUptimeMs,
    required this.activeCpuUptimeMs,
    required this.isCharging,
    required this.currentBatteryPercent,
    required this.isKilled,
    required this.lastShutdownTimestampMs,
    this.lastShutdownReason,
    this.windowHours = 24,
    this.sampleCount = 0,
  });

  final int rollingDropPercent;
  final int thresholdPercent;
  final int activeMicUptimeMs;
  final int activeCpuUptimeMs;
  final bool isCharging;
  final int currentBatteryPercent;
  final bool isKilled;
  final int lastShutdownTimestampMs;
  final String? lastShutdownReason;
  final int windowHours;
  final int sampleCount;

  factory BatteryGuardSnapshot.empty() => const BatteryGuardSnapshot(
        rollingDropPercent: 0,
        thresholdPercent: 40,
        activeMicUptimeMs: 0,
        activeCpuUptimeMs: 0,
        isCharging: false,
        currentBatteryPercent: -1,
        isKilled: false,
        lastShutdownTimestampMs: 0,
      );

  factory BatteryGuardSnapshot.fromMap(Map<String, dynamic> map) {
    return BatteryGuardSnapshot(
      rollingDropPercent: (map['rollingDropPercent'] as num?)?.toInt() ?? 0,
      thresholdPercent: (map['thresholdPercent'] as num?)?.toInt() ?? 40,
      activeMicUptimeMs: (map['activeMicUptimeMs'] as num?)?.toInt() ?? 0,
      activeCpuUptimeMs: (map['activeCpuUptimeMs'] as num?)?.toInt() ?? 0,
      isCharging: map['isCharging'] == true,
      currentBatteryPercent:
          (map['currentBatteryPercent'] as num?)?.toInt() ?? -1,
      isKilled: map['isKilled'] == true,
      lastShutdownTimestampMs:
          (map['lastShutdownTimestampMs'] as num?)?.toInt() ?? 0,
      lastShutdownReason: map['lastShutdownReason']?.toString(),
      windowHours: (map['windowHours'] as num?)?.toInt() ?? 24,
      sampleCount: (map['sampleCount'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Pure Dart rolling 24-hour 40% battery safety evaluator mirroring
/// `BatteryGuard.kt` for deterministic unit testing and UI previews.
class BatteryGuardModel {
  BatteryGuardModel({
    this.window = const Duration(hours: 24),
    this.thresholdPercent = 40,
  });

  final Duration window;
  final int thresholdPercent;

  final List<BatterySample> _samples = [];
  bool _isKilled = false;
  DateTime? _lastShutdownTime;
  String? _lastShutdownReason;

  bool get isKilled => _isKilled;
  DateTime? get lastShutdownTime => _lastShutdownTime;
  String? get lastShutdownReason => _lastShutdownReason;

  /// Records a battery sample and returns `true` if the kill-switch triggered.
  bool recordSample({
    required DateTime timestamp,
    required int percent,
    required bool isCharging,
  }) {
    final clamped = percent.clamp(0, 100);
    _samples.add(
      BatterySample(
        timestamp: timestamp,
        percent: clamped,
        isCharging: isCharging,
      ),
    );
    _pruneOld(timestamp);

    final drop = rollingDropPercent(now: timestamp);
    if (drop >= thresholdPercent && !_isKilled) {
      _isKilled = true;
      _lastShutdownTime = timestamp;
      _lastShutdownReason =
          '24-hour active uncharged battery drop reached $drop% (limit: $thresholdPercent%)';
      return true;
    }
    return _isKilled;
  }

  /// Sums uncharged downward battery transitions inside the rolling [window].
  int rollingDropPercent({DateTime? now}) {
    if (_samples.length < 2) return 0;
    final reference = now ?? _samples.last.timestamp;
    _pruneOld(reference);

    var drop = 0;
    for (var i = 1; i < _samples.length; i++) {
      final prev = _samples[i - 1];
      final curr = _samples[i];
      if (!prev.isCharging && !curr.isCharging && prev.percent > curr.percent) {
        drop += prev.percent - curr.percent;
      }
    }
    return drop;
  }

  /// Manual user restart clears the kill flag and starts a fresh baseline.
  void resetAfterManualRestart({
    required DateTime timestamp,
    required int currentPercent,
    required bool isCharging,
  }) {
    _samples
      ..clear()
      ..add(
        BatterySample(
          timestamp: timestamp,
          percent: currentPercent.clamp(0, 100),
          isCharging: isCharging,
        ),
      );
    _isKilled = false;
  }

  void _pruneOld(DateTime now) {
    final cutoff = now.subtract(window);
    _samples.removeWhere((s) => s.timestamp.isBefore(cutoff));
  }
}
