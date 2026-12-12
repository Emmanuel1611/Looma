import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:looma/domain/entities/location_sample.dart';
import 'package:looma/domain/logic/crash_detector.dart';
import 'package:looma/services/crash_settings.dart';
import 'package:looma/services/crash_watch.dart';

class _Harness {
  _Harness({this.enabled = true});

  bool enabled;
  CrashAnswer? answer;
  final accel = StreamController<double>.broadcast();
  final countdowns = <Duration>[];
  final outcomes = <String>[];
  final sos = <CrashSuspicion>[];
  bool sosFails = false;

  late final watch = CrashWatch(
    accelerometer: () => accel.stream,
    isEnabled: () async => enabled,
    answerSince: (_) async => answer,
    showCountdown: (left) async => countdowns.add(left),
    showOutcome: (title, _) async => outcomes.add(title),
    sendSos: (c) async {
      if (sosFails) throw StateError('offline');
      sos.add(c);
      return 'Amara';
    },
    // Short windows so the test runs in real time.
    detector: CrashDetector(
      settleDelay: const Duration(milliseconds: 20),
      confirmWindow: const Duration(milliseconds: 60),
    ),
    countdown: const Duration(milliseconds: 80),
    pollEvery: const Duration(milliseconds: 5),
  );

  Future<void> drive(double speed) =>
      watch.onSample(LocationSample(lat: 0, lng: 0, recordedAt: DateTime.now(), speed: speed));

  Future<void> crash() async {
    await drive(20);
    expect(watch.isSampling, isTrue);
    accel.add(70);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await drive(0);
  }
}

Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  test('no answer: counts down, then sends the SOS', () async {
    final h = _Harness();
    await h.crash();
    await wait(250);
    expect(h.countdowns, hasLength(1));
    expect(h.sos, hasLength(1));
    expect(h.outcomes, ['SOS sent to Amara']);
    expect(h.watch.isSampling, isFalse);
    await h.watch.stop();
  });

  test("I'm OK cancels the SOS", () async {
    final h = _Harness();
    await h.crash();
    await wait(90);
    h.answer = CrashAnswer.ok;
    await wait(150);
    expect(h.sos, isEmpty);
    expect(h.outcomes, ["Glad you're OK"]);
    await h.watch.stop();
  });

  test('a failed send says so', () async {
    final h = _Harness()..sosFails = true;
    await h.crash();
    await wait(250);
    expect(h.outcomes, ["Couldn't send the SOS"]);
    await h.watch.stop();
  });

  test('turned off: the accelerometer is never read', () async {
    final h = _Harness(enabled: false);
    await h.drive(20);
    expect(h.watch.isSampling, isFalse);
    await h.watch.stop();
  });

  test('only samples while driving', () async {
    final h = _Harness();
    await h.drive(1);
    expect(h.watch.isSampling, isFalse);
    await h.drive(20);
    expect(h.watch.isSampling, isTrue);
    await h.watch.stop();
    expect(h.watch.isSampling, isFalse);
  });
}
