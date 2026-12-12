import 'package:flutter_test/flutter_test.dart';
import 'package:looma/domain/entities/location_sample.dart';
import 'package:looma/domain/entities/saved_place.dart';
import 'package:looma/domain/logic/drive_analyzer.dart';
import 'package:looma/domain/logic/weekly_summary.dart';

final monday = DateTime(2026, 12, 7);

LocationSample p(double north, DateTime t) =>
    LocationSample(lat: 0.3 + north / 111195, lng: 32.5, recordedAt: t);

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
  lat: 0.3 + 6000 / 111195,
  lng: 32.5,
  radiusMeters: 150,
  createdBy: 'a',
);

/// One workday: home until 8:00, drive 6 km in 10 min, work until 17:00, drive back.
List<LocationSample> workday(DateTime day) {
  DateTime at(int h, int m, [int s = 0]) => DateTime(day.year, day.month, day.day, h, m, s);
  return [
    p(0, at(0, 10)),
    for (var i = 1; i <= 20; i++) p(i * 300.0, at(8, 0, i * 30)),
    p(6010, at(12, 0)),
    for (var i = 1; i <= 20; i++) p(6000 - i * 300.0, at(17, 0, i * 30)),
  ];
}

void main() {
  test('three workdays add up', () {
    final pts = [for (var d = 0; d < 3; d++) ...workday(DateTime(2026, 12, 7 + d))];
    final s = const WeeklySummaryBuilder().build(
      pts,
      start: monday,
      now: DateTime(2026, 12, 13, 20),
      speedLimit: fromKmh(80),
      places: const [home, work],
    );
    expect(s.days.length, 7);
    expect(s.activeDays, 3);
    expect(s.drives, 6);
    expect(s.driveMeters, closeTo(36000, 200));
    expect(kmh(s.topSpeed), closeTo(36, 1));
    expect(s.speedingEpisodes, 0);
    expect(s.timeAtPlaces.first.$1, 'Home', reason: 'nights at home outweigh workdays');
    expect(s.timeAtPlaces.map((e) => e.$1), containsAll(['Work', 'Home']));
    expect(s.busiestDay, isNotNull);
  });

  test('days after now stay empty and points outside the week are ignored', () {
    final pts = [...workday(DateTime(2026, 12, 6)), ...workday(DateTime(2026, 12, 8))];
    final s = const WeeklySummaryBuilder().build(
      pts,
      start: monday,
      now: DateTime(2026, 12, 9, 9),
      speedLimit: fromKmh(80),
      places: const [home, work],
    );
    expect(s.activeDays, 1);
    expect(s.days.last.distanceMeters, 0);
  });

  test('an empty week is empty', () {
    final s = const WeeklySummaryBuilder().build(
      const [],
      start: monday,
      now: DateTime(2026, 12, 13),
      speedLimit: fromKmh(80),
    );
    expect(s.isEmpty, isTrue);
    expect(s.busiestDay, isNull);
  });
}
