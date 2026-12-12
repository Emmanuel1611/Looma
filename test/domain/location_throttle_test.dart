import 'package:flutter_test/flutter_test.dart';
import 'package:looma/domain/entities/location_sample.dart';
import 'package:looma/domain/logic/location_throttle.dart';
import 'package:looma/domain/logic/power_profile.dart';

final t0 = DateTime(2026, 1, 1, 12);

// ~0.0001 deg latitude = 11.1 m
LocationSample at(double dLatMeters, Duration after, {double acc = 5, int? battery}) =>
    LocationSample(
      lat: 0.3 + dLatMeters / 111195,
      lng: 32.5,
      accuracy: acc,
      batteryLevel: battery,
      recordedAt: t0.add(after),
    );

void main() {
  late LocationThrottle throttle;
  const p = PowerProfile.high; // 25 m filter, 20 s min interval, 10 min heartbeat

  setUp(() => throttle = LocationThrottle());

  WriteDecision feed(LocationSample s) {
    final d = throttle.evaluate(s, p);
    if (d.shouldWrite) throttle.markWritten(s);
    return d;
  }

  test('first fix is written with history', () {
    final d = feed(at(0, Duration.zero));
    expect(d.reason, WriteReason.firstFix);
    expect(d.appendHistory, isTrue);
  });

  test('GPS jitter while sitting still is ignored', () {
    feed(at(0, Duration.zero));
    var writes = 0;
    for (var i = 1; i <= 50; i++) {
      if (feed(at((i % 3) * 8.0, Duration(seconds: i * 10))).shouldWrite) writes++;
    }
    expect(writes, 0);
  });

  test('real movement writes, but no faster than minWriteInterval', () {
    feed(at(0, Duration.zero));
    expect(feed(at(40, const Duration(seconds: 5))).shouldWrite, isFalse);
    final d = feed(at(80, const Duration(seconds: 25)));
    expect(d.reason, WriteReason.moved);
    expect(d.appendHistory, isTrue);
  });

  test('movement smaller than the fix accuracy is not movement', () {
    feed(at(0, Duration.zero));
    expect(feed(at(40, const Duration(minutes: 1), acc: 60)).shouldWrite, isFalse);
  });

  test('heartbeat refreshes the live doc without a history point', () {
    feed(at(0, Duration.zero));
    final d = feed(at(2, const Duration(minutes: 11)));
    expect(d.reason, WriteReason.heartbeat);
    expect(d.appendHistory, isFalse);
  });

  test('a big battery drop is reported even when stationary', () {
    feed(at(0, Duration.zero, battery: 60));
    expect(feed(at(0, const Duration(minutes: 1), battery: 55)).shouldWrite, isFalse);
    final d = feed(at(0, const Duration(minutes: 2), battery: 49));
    expect(d.reason, WriteReason.batteryChanged);
  });

  test('a failed write is retried on the next fix', () {
    final first = at(0, Duration.zero);
    expect(throttle.evaluate(first, p).shouldWrite, isTrue);
    // not marked written
    expect(throttle.evaluate(at(1, const Duration(seconds: 1)), p).reason, WriteReason.firstFix);
  });

  test('stationary detector needs the window to elapse inside the radius', () {
    final det = StationaryDetector();
    expect(det.update(at(0, Duration.zero)), isFalse);
    expect(det.update(at(10, const Duration(minutes: 3))), isFalse);
    expect(det.update(at(15, const Duration(minutes: 6))), isTrue);
    expect(det.update(at(200, const Duration(minutes: 7))), isFalse);
  });
}
