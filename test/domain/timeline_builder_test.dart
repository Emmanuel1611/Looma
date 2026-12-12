import 'package:flutter_test/flutter_test.dart';
import 'package:looma/domain/entities/location_sample.dart';
import 'package:looma/domain/entities/saved_place.dart';
import 'package:looma/domain/logic/timeline_builder.dart';

final t0 = DateTime(2026, 12, 12, 7);

/// A point [north] meters north of the origin, [min] minutes after 7:00.
LocationSample p(double north, int min) => LocationSample(
  lat: 0.3 + north / 111195,
  lng: 32.5,
  recordedAt: t0.add(Duration(minutes: min)),
);

const home = SavedPlace(
  id: 'h',
  name: 'Home',
  lat: 0.3,
  lng: 32.5,
  radiusMeters: 100,
  createdBy: 'a',
);
const work = SavedPlace(
  id: 'w',
  name: 'Work',
  lat: 0.3 + 5000 / 111195,
  lng: 32.5,
  radiusMeters: 150,
  createdBy: 'a',
);

void main() {
  const builder = TimelineBuilder();

  test('home, commute, work: two stops and one trip', () {
    final pts = [
      p(0, 0), // at home since 7:00
      // leaves 8:00, ~5 km in 20 min, one fix a minute
      for (var i = 1; i <= 20; i++) p(i * 250.0, 60 + i),
      p(5010, 120), // a small move at work
    ];
    final t = builder.build(pts, until: t0.add(const Duration(hours: 10)), places: [home, work]);

    expect(t.entries.map((e) => e.runtimeType), [TimelineStop, TimelineTrip, TimelineStop]);
    final homeStop = t.entries[0] as TimelineStop;
    expect(homeStop.place?.name, 'Home');
    expect(homeStop.duration, const Duration(minutes: 61));
    final trip = t.entries[1] as TimelineTrip;
    expect(trip.start, homeStop.end, reason: 'rows do not overlap');
    expect(trip.distanceMeters, closeTo(5000, 60));
    final workStop = t.entries[2] as TimelineStop;
    expect(workStop.place?.name, 'Work');
    expect(workStop.end, t0.add(const Duration(hours: 10)), reason: 'still there at the end');
    expect(t.stops.length, 2);
    expect(t.distanceMeters, closeTo(5000, 60));
  });

  test('a short pause is part of the trip, not a stop', () {
    final pts = [
      p(0, 0),
      p(400, 1),
      p(800, 2),
      p(810, 4), // 2 minutes at a light
      p(1200, 5),
      p(1600, 6),
    ];
    final t = builder.build(pts, until: t0.add(const Duration(minutes: 6)));
    expect(t.entries.length, 1);
    expect(t.entries.single, isA<TimelineTrip>());
    expect(t.stops, isEmpty);
  });

  test('a stop with no saved place nearby is unnamed', () {
    final t = builder.build([p(20000, 0)], until: t0.add(const Duration(hours: 1)), places: [home]);
    final stop = t.entries.single as TimelineStop;
    expect(stop.place, isNull);
    expect(stop.duration, const Duration(hours: 1));
  });

  test('empty input gives an empty timeline; order does not matter', () {
    expect(builder.build(const [], until: t0).isEmpty, isTrue);
    final shuffled = [p(5000, 30), p(0, 0), p(2500, 15)];
    final t = builder.build(shuffled, until: t0.add(const Duration(minutes: 30)));
    expect(t.points.first.recordedAt, t0);
  });
}
