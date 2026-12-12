import 'package:flutter_test/flutter_test.dart';
import 'package:looma/domain/entities/location_sample.dart';
import 'package:looma/domain/entities/trip.dart';
import 'package:looma/domain/logic/trip_progress.dart';

final t0 = DateTime(2026, 12, 12, 17);

/// [north] meters north of the origin, [sec] seconds after 17:00.
LocationSample p(double north, int sec, {double? speed}) => LocationSample(
  lat: 0.3 + north / 111195,
  lng: 32.5,
  accuracy: 10,
  speed: speed,
  recordedAt: t0.add(Duration(seconds: sec)),
);

/// Home is 6 km north.
final trip = Trip(
  uid: 'a',
  destName: 'Home',
  destLat: 0.3 + 6000 / 111195,
  destLng: 32.5,
  arriveRadius: 150,
  status: TripStatus.active,
  startedAt: t0,
);

void main() {
  test('driving at 10 m/s gives an ETA from measured speed', () {
    final tracker = TripProgressTracker(minWriteInterval: Duration.zero);
    TripProgressUpdate? last;
    for (var i = 0; i <= 12; i++) {
      final a = tracker.onSample(trip, p(i * 100.0, i * 10));
      if (a is TripProgressUpdate) last = a;
    }
    // At 1.2 km after 120 s: 4.8 km straight * 1.3 = 6.24 km at 10 m/s.
    expect(last, isNotNull);
    expect(last!.remainingMeters, closeTo(6240, 30));
    // 6.24 km at the measured 10 m/s is about 624 s after 17:02.
    final secs = last.etaAt.difference(t0.add(const Duration(seconds: 120))).inSeconds;
    expect(secs, closeTo(624, 10));
  });

  test('writes at most every 2 minutes unless the ETA jumps', () {
    final tracker = TripProgressTracker();
    var writes = 0;
    // 10 minutes at a steady 10 m/s, a fix every 10 s.
    for (var i = 0; i <= 54; i++) {
      if (tracker.onSample(trip, p(i * 100.0, i * 10)) is TripProgressUpdate) writes++;
    }
    expect(writes, inInclusiveRange(4, 8));
  });

  test('arrives inside the radius, once trip is reached', () {
    final tracker = TripProgressTracker();
    expect(tracker.onSample(trip, p(5000, 0)), isA<TripProgressUpdate>());
    expect(tracker.onSample(trip, p(5900, 60)), isA<TripArrived>());
  });

  test('without a measured speed, assumes driving for long trips', () {
    final e = EtaEstimator();
    expect(e.timeFor(8300), const Duration(seconds: 1000));
    expect(e.timeFor(700), const Duration(seconds: 500), reason: 'walking pace');
  });

  test('a forgotten trip expires after 12 hours', () {
    final tracker = TripProgressTracker();
    expect(tracker.onSample(trip, p(0, 13 * 3600)), isA<TripExpired>());
  });

  test('finished trips are ignored', () {
    final done = Trip(
      uid: 'a',
      destName: 'Home',
      destLat: trip.destLat,
      destLng: trip.destLng,
      arriveRadius: 150,
      status: TripStatus.arrived,
      startedAt: t0,
    );
    expect(TripProgressTracker().onSample(done, p(5990, 0)), isA<TripNoChange>());
  });
}
