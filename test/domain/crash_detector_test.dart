import 'package:flutter_test/flutter_test.dart';
import 'package:looma/domain/logic/crash_detector.dart';

void main() {
  final t0 = DateTime(2026, 12, 12, 10);
  DateTime at(int s) => t0.add(Duration(seconds: s));
  const g = 9.81;

  test('a jolt while driving, then standing still, is a suspected crash once', () {
    final d = CrashDetector();
    for (var s = 0; s <= 20; s += 2) {
      d.addSpeed(16, at(s)); // ~58 km/h
    }
    expect(d.isDriving(at(21)), isTrue);
    d.addAcceleration(6 * g, at(21));
    d.addAcceleration(8 * g, at(21));
    d.addSpeed(0.5, at(35));
    expect(d.check(at(40)), isNull, reason: 'still inside the confirm window');
    final hit = d.check(at(51));
    expect(hit, isNotNull);
    expect(hit!.at, at(21));
    expect(hit.peakG, closeTo(8, 0.01));
    expect(d.check(at(52)), isNull);
  });

  test('a dropped phone at walking speed is ignored', () {
    final d = CrashDetector();
    d.addSpeed(1.4, at(0));
    d.addAcceleration(10 * g, at(1));
    expect(d.isWatching, isFalse);
    expect(d.check(at(60)), isNull);
  });

  test('a jolt while the car keeps going is dismissed', () {
    final d = CrashDetector();
    d.addSpeed(20, at(0));
    d.addAcceleration(5 * g, at(5));
    d.addSpeed(18, at(8)); // too soon to count: could be the last pre-crash fix
    expect(d.isWatching, isTrue);
    d.addSpeed(19, at(17));
    expect(d.check(at(40)), isNull);
    expect(d.isWatching, isFalse);
  });

  test('hard braking under 4 g and old driving do not count', () {
    final d = CrashDetector();
    d.addSpeed(20, at(0));
    d.addAcceleration(2.5 * g, at(5));
    expect(d.isWatching, isFalse);
    d.addAcceleration(6 * g, at(45)); // last driving fix 45 s ago
    expect(d.isWatching, isFalse);
  });

  test('no second alarm during the cooldown', () {
    final d = CrashDetector();
    d.addSpeed(20, at(0));
    d.addAcceleration(6 * g, at(1));
    expect(d.check(at(31)), isNotNull);
    d.addSpeed(20, at(100));
    d.addAcceleration(6 * g, at(101));
    expect(d.isWatching, isFalse);
    d.addSpeed(20, at(700));
    d.addAcceleration(6 * g, at(701));
    expect(d.isWatching, isTrue);
  });
}
