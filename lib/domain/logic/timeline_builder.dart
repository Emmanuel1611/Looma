import '../../core/geo.dart';
import '../entities/location_sample.dart';
import '../entities/saved_place.dart';

/// One row of a day's timeline: either a place someone stayed, or the
/// journey between two stays.
sealed class TimelineEntry {
  const TimelineEntry({required this.start, required this.end});
  final DateTime start;
  final DateTime end;
  Duration get duration => end.difference(start);
}

class TimelineStop extends TimelineEntry {
  const TimelineStop({
    required super.start,
    required super.end,
    required this.lat,
    required this.lng,
    this.place,
  });

  final double lat;
  final double lng;

  /// The saved place this stop falls inside, if any.
  final SavedPlace? place;
}

class TimelineTrip extends TimelineEntry {
  const TimelineTrip({
    required super.start,
    required super.end,
    required this.points,
    required this.distanceMeters,
  });

  /// The breadcrumbs of the trip, including the stops at either end.
  final List<LocationSample> points;
  final double distanceMeters;
}

class DayTimeline {
  const DayTimeline({required this.entries, required this.points});

  final List<TimelineEntry> entries;

  /// Every breadcrumb of the day in time order, for drawing the route.
  final List<LocationSample> points;

  double get distanceMeters =>
      entries.whereType<TimelineTrip>().fold(0, (sum, t) => sum + t.distanceMeters);

  Iterable<TimelineStop> get stops => entries.whereType<TimelineStop>();

  bool get isEmpty => points.isEmpty;
}

/// Turns a day of breadcrumbs into stops and trips.
///
/// History is written only when the phone moves (see `LocationThrottle`),
/// so a long stay usually looks like one point followed by a time gap. A
/// stay therefore lasts from its first point until the first point outside
/// it (or until [until] if the day ends there).
class TimelineBuilder {
  const TimelineBuilder({this.stopRadiusMeters = 150, this.minStop = const Duration(minutes: 5)});

  /// Points within this distance of a stay's first point belong to it.
  final double stopRadiusMeters;

  /// Shorter stays (traffic lights, a quick drop-off) count as travel.
  final Duration minStop;

  /// [samples] can be in any order. [until] caps a stay that's still going
  /// on at the end of the data: now for today, midnight for a past day.
  DayTimeline build(
    List<LocationSample> samples, {
    required DateTime until,
    List<SavedPlace> places = const [],
  }) {
    final pts = [...samples]..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
    if (pts.isEmpty) return const DayTimeline(entries: [], points: []);

    // 1. Group consecutive points into clusters around a first point.
    final clusters = <List<LocationSample>>[];
    for (final p in pts) {
      final current = clusters.isEmpty ? null : clusters.last;
      if (current != null &&
          distanceInMeters(current.first.lat, current.first.lng, p.lat, p.lng) <=
              stopRadiusMeters) {
        current.add(p);
      } else {
        clusters.add([p]);
      }
    }

    // 2. A cluster is a stop if the person stayed long enough, counting the
    //    gap until they were next seen somewhere else.
    final stopIndexes = <int>{};
    final stopEnds = <int, DateTime>{};
    for (var i = 0; i < clusters.length; i++) {
      final c = clusters[i];
      final end = i + 1 < clusters.length
          ? clusters[i + 1].first.recordedAt
          : _max(c.last.recordedAt, until);
      if (end.difference(c.first.recordedAt) >= minStop) {
        stopIndexes.add(i);
        stopEnds[i] = end;
      }
    }

    // 3. Walk the clusters: stops become TimelineStop, runs of non-stop
    //    clusters between them become one TimelineTrip.
    final entries = <TimelineEntry>[];
    var tripPoints = <LocationSample>[];
    // A trip starts when the stop before it ends, so rows never overlap.
    DateTime? tripStart;

    void closeTrip(LocationSample? arrival) {
      if (arrival != null) tripPoints.add(arrival);
      if (tripPoints.length >= 2) {
        entries.add(
          TimelineTrip(
            start: tripStart ?? tripPoints.first.recordedAt,
            end: tripPoints.last.recordedAt,
            points: List.unmodifiable(tripPoints),
            distanceMeters: _length(tripPoints),
          ),
        );
      }
      tripPoints = [];
      tripStart = null;
    }

    for (var i = 0; i < clusters.length; i++) {
      final c = clusters[i];
      if (stopIndexes.contains(i)) {
        closeTrip(c.first);
        final (lat, lng) = _centre(c);
        entries.add(
          TimelineStop(
            start: c.first.recordedAt,
            end: stopEnds[i]!,
            lat: lat,
            lng: lng,
            place: _placeAt(lat, lng, places),
          ),
        );
        // The next trip departs from this stop.
        tripPoints = [c.last];
        tripStart = stopEnds[i];
      } else {
        tripPoints.addAll(c);
      }
    }
    closeTrip(null);

    return DayTimeline(entries: List.unmodifiable(entries), points: List.unmodifiable(pts));
  }

  static DateTime _max(DateTime a, DateTime b) => a.isAfter(b) ? a : b;

  static double _length(List<LocationSample> pts) {
    var sum = 0.0;
    for (var i = 1; i < pts.length; i++) {
      sum += distanceInMeters(pts[i - 1].lat, pts[i - 1].lng, pts[i].lat, pts[i].lng);
    }
    return sum;
  }

  static (double, double) _centre(List<LocationSample> c) {
    var lat = 0.0, lng = 0.0;
    for (final p in c) {
      lat += p.lat;
      lng += p.lng;
    }
    return (lat / c.length, lng / c.length);
  }

  static SavedPlace? _placeAt(double lat, double lng, List<SavedPlace> places) {
    SavedPlace? best;
    var bestDist = double.infinity;
    for (final p in places) {
      final d = distanceInMeters(lat, lng, p.lat, p.lng);
      if (d <= p.radiusMeters + 50 && d < bestDist) {
        best = p;
        bestDist = d;
      }
    }
    return best;
  }
}
