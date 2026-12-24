import 'package:flutter_test/flutter_test.dart';
import 'package:own_ai/core/battery_guard_model.dart';

void main() {
  group('BatteryGuardModel rolling 24h 40% kill-switch', () {
    test('does not trigger below 40% and ignores charging samples', () {
      final guard = BatteryGuardModel();
      final t0 = DateTime(2026, 12, 24, 0, 0);

      expect(guard.recordSample(timestamp: t0, percent: 90, isCharging: false), isFalse);
      expect(guard.recordSample(timestamp: t0.add(const Duration(hours: 2)), percent: 70, isCharging: false), isFalse);
      // Charging transitions should not count as drops.
      expect(guard.recordSample(timestamp: t0.add(const Duration(hours: 3)), percent: 60, isCharging: true), isFalse);
      expect(guard.recordSample(timestamp: t0.add(const Duration(hours: 4)), percent: 85, isCharging: true), isFalse);
      expect(guard.recordSample(timestamp: t0.add(const Duration(hours: 5)), percent: 80, isCharging: false), isFalse);
      expect(guard.recordSample(timestamp: t0.add(const Duration(hours: 7)), percent: 70, isCharging: false), isFalse);

      expect(guard.rollingDropPercent(now: t0.add(const Duration(hours: 7))), 30);
      expect(guard.isKilled, isFalse);
    });

    test('triggers kill-switch at 40% uncharged drop inside 24h window', () {
      final guard = BatteryGuardModel();
      final t0 = DateTime(2026, 12, 24, 0, 0);

      guard.recordSample(timestamp: t0, percent: 100, isCharging: false);
      guard.recordSample(timestamp: t0.add(const Duration(hours: 4)), percent: 80, isCharging: false);
      final killed = guard.recordSample(timestamp: t0.add(const Duration(hours: 8)), percent: 60, isCharging: false);

      expect(killed, isTrue);
      expect(guard.isKilled, isTrue);
      expect(guard.lastShutdownReason, contains('40%'));
    });

    test('prunes drops older than 24 hours', () {
      final guard = BatteryGuardModel();
      final t0 = DateTime(2026, 12, 23, 0, 0);

      guard.recordSample(timestamp: t0, percent: 100, isCharging: false);
      guard.recordSample(timestamp: t0.add(const Duration(hours: 2)), percent: 70, isCharging: false);

      // 25 hours after t0+2h, old 30% drop falls outside window.
      final later = t0.add(const Duration(hours: 28));
      expect(guard.recordSample(timestamp: later, percent: 80, isCharging: false), isFalse);
      expect(guard.recordSample(timestamp: later.add(const Duration(hours: 2)), percent: 60, isCharging: false), isFalse);
      expect(guard.rollingDropPercent(now: later.add(const Duration(hours: 2))), 20);
      expect(guard.isKilled, isFalse);
    });

    test('requires manual restart to clear kill state', () {
      final guard = BatteryGuardModel();
      final t0 = DateTime(2026, 12, 24, 0, 0);

      guard.recordSample(timestamp: t0, percent: 80, isCharging: false);
      guard.recordSample(timestamp: t0.add(const Duration(hours: 1)), percent: 35, isCharging: false);
      expect(guard.isKilled, isTrue);

      guard.resetAfterManualRestart(
        timestamp: t0.add(const Duration(hours: 2)),
        currentPercent: 50,
        isCharging: false,
      );
      expect(guard.isKilled, isFalse);
      expect(guard.rollingDropPercent(now: t0.add(const Duration(hours: 2))), 0);
    });
  });
}
