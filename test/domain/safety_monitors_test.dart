import 'package:flutter_test/flutter_test.dart';
import 'package:looma/domain/logic/low_battery_monitor.dart';
import 'package:looma/domain/logic/stale_location_monitor.dart';

void main() {
  group('LowBatteryMonitor', () {
    test('fires once below the threshold, re-arms when charging or recovered', () {
      final m = LowBatteryMonitor();
      expect(m.update(level: 40, isCharging: false), isFalse);
      expect(m.update(level: 14, isCharging: false), isTrue);
      expect(m.update(level: 13, isCharging: false), isFalse);
      expect(m.update(level: 16, isCharging: false), isFalse);
      expect(m.update(level: 14, isCharging: false), isFalse, reason: 'hovering does not spam');
      expect(m.update(level: 14, isCharging: true), isFalse);
      expect(m.update(level: 13, isCharging: false), isTrue);
      expect(m.update(level: 30, isCharging: false), isFalse);
      expect(m.update(level: 9, isCharging: false), isTrue);
    });

    test('ignores unknown levels and low levels while charging', () {
      final m = LowBatteryMonitor();
      expect(m.update(level: null, isCharging: false), isFalse);
      expect(m.update(level: 5, isCharging: true), isFalse);
      expect(m.armed, isTrue);
    });
  });

  group('StaleLocationMonitor', () {
    final t0 = DateTime(2026, 12, 12, 9);
    DateTime at(int minutes) => t0.add(Duration(minutes: minutes));

    test('flags a partner silent for an hour, once per quiet spell', () {
      final m = StaleLocationMonitor();
      m.noteUpdate(at(0), now: at(0));
      expect(m.check(at(59)), isFalse);
      expect(m.check(at(61)), isTrue);
      expect(m.check(at(120)), isFalse);
      m.noteUpdate(at(130), now: at(130));
      expect(m.check(at(150)), isFalse);
      expect(m.check(at(191)), isTrue);
    });

    test('stays quiet after an explicit stop', () {
      final m = StaleLocationMonitor();
      m.noteUpdate(at(0), now: at(0));
      m.noteExplicitStop(at(5));
      expect(m.check(at(120)), isFalse);
      m.noteUpdate(at(130), now: at(130));
      expect(m.check(at(200)), isTrue, reason: 'sharing resumed, then went quiet');
    });

    test('a spell that began before we started watching is not announced', () {
      final m = StaleLocationMonitor();
      m.noteUpdate(at(0), now: at(300));
      expect(m.check(at(305)), isFalse);
      m.noteUpdate(at(310), now: at(310));
      expect(m.check(at(371)), isTrue);
    });

    test('older or repeated timestamps do not reset the spell', () {
      final m = StaleLocationMonitor();
      m.noteUpdate(at(10), now: at(10));
      m.noteUpdate(at(5), now: at(80));
      expect(m.check(at(80)), isTrue);
      m.noteUpdate(at(10), now: at(90));
      expect(m.check(at(95)), isFalse);
    });
  });
}
