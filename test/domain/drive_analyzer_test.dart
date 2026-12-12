import 'package:flutter_test/flutter_test.dart';
import 'package:looma/domain/entities/location_sample.dart';
import 'package:looma/domain/logic/drive_analyzer.dart';
import 'package:looma/domain/logic/timeline_builder.dart';

final t0 = DateTime(2026, 12, 12, 8);

/// [north] meters north of the origin, [sec] seconds after 8:00.
LocationSample p(double north, int sec, {double? speed}) => LocationSample(
  lat: 0.3 + north / 111195,
  lng: 32.5,
  speed: speed,
  recordedAt: t0.add(Duration(seconds: sec)),
);

/// The single trip of a day that starts and ends with a long stop.
TimelineTrip tripOf(List<LocationSample> moving) {
  final pts = [p(0, -3600), ...moving, p(_north(moving.last), 999999)];
  final t = const TimelineBuilder().build(pts, until: t0.add(const Duration(days: 1)));
  return t.entries.whereType<TimelineTrip>().single;
}

double _north(LocationSample s) => (s.lat - 0.3) * 111195;

void main() {
  const analyzer = DriveAnalyzer();
  final limit = fromKmh(80);

  test('a 60 km/h drive with a stretch at 100 km/h', () {
    final pts = [
      // 5 min at ~60 km/h (500 m per 30 s)
      for (var i = 1; i <= 10; i++) p(i * 500.0, i * 30),
      // 1.5 min at ~100 km/h (~833 m per 30 s)
      for (var i = 1; i <= 3; i++) p(5000 + i * 833.0, 300 + i * 30),
      // back to 60 km/h
      for (var i = 1; i <= 4; i++) p(7500 + i * 500.0, 390 + i * 30),
    ];
    final d = analyzer.analyze(tripOf(pts), speedLimit: limit)!;
    expect(kmh(d.topSpeed), closeTo(100, 2));
    expect(d.speedingEpisodes, 1);
    expect(d.timeOverLimit, const Duration(seconds: 90));
    expect(d.distanceMeters, closeTo(9500, 50));
  });

  test('a walk is not a drive', () {
    final pts = [for (var i = 1; i <= 20; i++) p(i * 42.0, i * 30)]; // ~5 km/h, 840 m
    expect(analyzer.analyze(tripOf(pts), speedLimit: limit), isNull);
  });

  test('a GPS jump does not count as top speed', () {
    final pts = [
      for (var i = 1; i <= 6; i++) p(i * 400.0, i * 30), // ~48 km/h
      p(2400 + 3000, 190), // teleport 3 km in 10 s
      p(2400 + 400, 220),
      p(2400 + 800, 250),
    ];
    final d = analyzer.analyze(tripOf(pts), speedLimit: limit)!;
    expect(kmh(d.topSpeed), lessThan(100));
  });

  test('the GPS reported speed is used when higher than the average', () {
    final pts = [for (var i = 1; i <= 6; i++) p(i * 400.0, i * 30, speed: i == 3 ? 25 : null)];
    final d = analyzer.analyze(tripOf(pts), speedLimit: limit)!;
    expect(kmh(d.topSpeed), closeTo(90, 0.5));
    expect(d.speedingEpisodes, 1);
  });
}
