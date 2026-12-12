import '../../core/geo.dart';
import '../entities/location_sample.dart';
import 'timeline_builder.dart';

/// Driving numbers for one trip of the timeline.
class DriveStats {
  const DriveStats({
    required this.distanceMeters,
    required this.duration,
    required this.topSpeed,
    required this.averageSpeed,
    required this.speedingEpisodes,
    required this.timeOverLimit,
  });

  final double distanceMeters;
  final Duration duration;

  /// m/s. Highest believable speed seen during the trip.
  final double topSpeed;

  /// m/s, distance over time.
  final double averageSpeed;

  /// How many separate times the speed went over the limit.
  final int speedingEpisodes;
  final Duration timeOverLimit;
}

/// Works out which trips were drives and how they went, from the
/// breadcrumbs Looma already saves. Nothing extra is recorded.
///
/// Points are written every 20 s to 3 min while moving, so this can't see
/// hard braking or phone use the way a dedicated driving sensor can. It
/// reports what the points can show reliably: distance, time, top speed and
/// time spent over a chosen limit.
class DriveAnalyzer {
  const DriveAnalyzer({
    this.minAverageSpeed = 5.5,
    this.minTopSpeed = 8.3,
    this.minDistanceMeters = 800,
    this.maxBelievableSpeed = 60,
    this.minSegment = const Duration(seconds: 5),
  });

  /// A trip averaging over ~20 km/h is a drive (or a boda ride)…
  final double minAverageSpeed;

  /// …or one that touched ~30 km/h, which walking and cycling rarely do.
  final double minTopSpeed;

  /// Very short hops are ignored.
  final double minDistanceMeters;

  /// m/s (~216 km/h). Anything faster is a GPS jump, not driving.
  final double maxBelievableSpeed;

  /// Points closer together in time than this give noisy speeds.
  final Duration minSegment;

  /// Speeds between consecutive points, m/s, with their durations.
  List<(double, Duration)> _segments(List<LocationSample> pts) {
    final out = <(double, Duration)>[];
    for (var i = 1; i < pts.length; i++) {
      final a = pts[i - 1], b = pts[i];
      final dt = b.recordedAt.difference(a.recordedAt);
      // Too close together is noisy; a long gap is a pause, not driving.
      if (dt < minSegment || dt > const Duration(minutes: 10)) continue;
      var v = distanceInMeters(a.lat, a.lng, b.lat, b.lng) / (dt.inMilliseconds / 1000);
      // The GPS's own reading at the fix is often better than the average.
      final reported = b.speed;
      if (reported != null && reported > v && reported <= maxBelievableSpeed) v = reported;
      if (v > maxBelievableSpeed) continue;
      out.add((v, dt));
    }
    return out;
  }

  /// Stats for [trip], or null if it wasn't a drive.
  DriveStats? analyze(TimelineTrip trip, {required double speedLimit}) {
    final pts = trip.points;
    if (pts.length < 2 || trip.distanceMeters < minDistanceMeters) return null;
    // Starts when the stop before ended, not at the stop's last saved point.
    final moving = trip.duration;
    if (moving.inSeconds <= 0) return null;
    final segments = _segments(pts);
    if (segments.isEmpty) return null;

    final average = trip.distanceMeters / moving.inSeconds;
    final top = segments.map((s) => s.$1).reduce((a, b) => a > b ? a : b);
    if (average < minAverageSpeed && top < minTopSpeed) return null;

    var episodes = 0;
    var over = Duration.zero;
    var wasOver = false;
    for (final (v, dt) in segments) {
      final isOver = v > speedLimit;
      if (isOver) {
        over += dt;
        if (!wasOver) episodes++;
      }
      wasOver = isOver;
    }

    return DriveStats(
      distanceMeters: trip.distanceMeters,
      duration: moving,
      topSpeed: top,
      averageSpeed: average,
      speedingEpisodes: episodes,
      timeOverLimit: over,
    );
  }
}

/// km/h <-> m/s helpers for the UI.
double kmh(double metersPerSecond) => metersPerSecond * 3.6;
double fromKmh(double kmh) => kmh / 3.6;
