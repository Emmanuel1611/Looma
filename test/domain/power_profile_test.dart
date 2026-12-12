import 'package:flutter_test/flutter_test.dart';
import 'package:looma/domain/logic/power_profile.dart';

void main() {
  PowerProfile pick(int? level, {bool charging = false, bool still = false, bool saver = false}) =>
      PowerProfile.select(
        batteryLevel: level,
        isCharging: charging,
        isStationary: still,
        isPowerSaveMode: saver,
      );

  test('charging always gets the precise profile', () {
    expect(pick(5, charging: true), PowerProfile.high);
    expect(pick(80, charging: true, still: true), PowerProfile.high);
  });

  test('battery level drives the profile', () {
    expect(pick(90), PowerProfile.high);
    expect(pick(35), PowerProfile.balanced);
    expect(pick(15), PowerProfile.saver);
    expect(pick(null), PowerProfile.high);
  });

  test('stationary drops one level, OS power saver forces saver', () {
    expect(pick(90, still: true), PowerProfile.balanced);
    expect(pick(35, still: true), PowerProfile.saver);
    expect(pick(90, saver: true), PowerProfile.saver);
  });

  test('cheaper profiles filter more and write less often', () {
    final ordered = [PowerProfile.high, PowerProfile.balanced, PowerProfile.saver];
    for (var i = 1; i < ordered.length; i++) {
      expect(ordered[i].distanceFilterMeters, greaterThan(ordered[i - 1].distanceFilterMeters));
      expect(ordered[i].minWriteInterval, greaterThan(ordered[i - 1].minWriteInterval));
    }
  });
}
