import '../entities/location_sample.dart';
import '../entities/saved_place.dart';
import 'drive_analyzer.dart';
import 'timeline_builder.dart';

class DaySummary {
  const DaySummary({
    required this.date,
    required this.distanceMeters,
    required this.driveMeters,
    required this.stops,
  });

  /// Local midnight of the day.
  final DateTime date;
  final double distanceMeters;
  final double driveMeters;
  final int stops;
}

class WeeklySummary {
  const WeeklySummary({
    required this.start,
    required this.days,
    required this.timeAtPlaces,
    required this.drives,
    required this.driveMeters,
    required this.topSpeed,
    required this.speedingEpisodes,
  });

  /// Local midnight of the first day.
  final DateTime start;

  /// Seven entries, oldest first.
  final List<DaySummary> days;

  /// Saved place name -> total time there, longest first.
  final List<(String, Duration)> timeAtPlaces;
  final int drives;
  final double driveMeters;

  /// m/s, 0 if there were no drives.
  final double topSpeed;
  final int speedingEpisodes;

  double get distanceMeters => days.fold(0, (s, d) => s + d.distanceMeters);
  int get activeDays => days.where((d) => d.distanceMeters > 0).length;
  bool get isEmpty => activeDays == 0 && timeAtPlaces.isEmpty;

  DaySummary? get busiestDay {
    final active = days.where((d) => d.distanceMeters > 0);
    if (active.isEmpty) return null;
    return active.reduce((a, b) => a.distanceMeters >= b.distanceMeters ? a : b);
  }
}

/// Rolls a week of breadcrumbs up into totals, one day at a time, using the
/// same timeline and drive rules as the History screen so the numbers match.
class WeeklySummaryBuilder {
  const WeeklySummaryBuilder({
    this.timeline = const TimelineBuilder(),
    this.drives = const DriveAnalyzer(),
  });

  final TimelineBuilder timeline;
  final DriveAnalyzer drives;

  WeeklySummary build(
    List<LocationSample> samples, {
    required DateTime start,
    required DateTime now,
    required double speedLimit,
    List<SavedPlace> places = const [],
  }) {
    final day0 = DateTime(start.year, start.month, start.day);
    final byDay = List.generate(7, (_) => <LocationSample>[]);
    for (final s in samples) {
      final local = s.recordedAt.toLocal();
      final i = DateTime(local.year, local.month, local.day).difference(day0).inDays;
      if (i >= 0 && i < 7) byDay[i].add(s);
    }

    final days = <DaySummary>[];
    final placeTime = <String, Duration>{};
    var driveCount = 0, driveMeters = 0.0, top = 0.0, episodes = 0;

    for (var i = 0; i < 7; i++) {
      final date = DateTime(day0.year, day0.month, day0.day + i);
      final next = DateTime(day0.year, day0.month, day0.day + i + 1);
      if (date.isAfter(now)) {
        days.add(DaySummary(date: date, distanceMeters: 0, driveMeters: 0, stops: 0));
        continue;
      }
      final t = timeline.build(byDay[i], until: now.isBefore(next) ? now : next, places: places);
      var dayDrive = 0.0;
      for (final trip in t.entries.whereType<TimelineTrip>()) {
        final d = drives.analyze(trip, speedLimit: speedLimit);
        if (d == null) continue;
        driveCount++;
        dayDrive += d.distanceMeters;
        if (d.topSpeed > top) top = d.topSpeed;
        episodes += d.speedingEpisodes;
      }
      driveMeters += dayDrive;
      for (final s in t.stops) {
        final name = s.place?.name;
        if (name == null) continue;
        placeTime[name] = (placeTime[name] ?? Duration.zero) + s.duration;
      }
      days.add(
        DaySummary(
          date: date,
          distanceMeters: t.distanceMeters,
          driveMeters: dayDrive,
          stops: t.stops.length,
        ),
      );
    }

    final ranked = placeTime.entries.map((e) => (e.key, e.value)).toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));
    return WeeklySummary(
      start: day0,
      days: days,
      timeAtPlaces: ranked,
      drives: driveCount,
      driveMeters: driveMeters,
      topSpeed: top,
      speedingEpisodes: episodes,
    );
  }
}
