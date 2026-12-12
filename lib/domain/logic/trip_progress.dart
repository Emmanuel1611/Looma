import '../../core/geo.dart';
import '../entities/location_sample.dart';
import '../entities/trip.dart';

/// Estimates arrival time without a routing service (none is free to call
/// from every phone). Straight-line distance times [roadFactor], divided by
/// the speed the person has actually been moving at recently.
class EtaEstimator {
  EtaEstimator({
    this.roadFactor = 1.3,
    this.window = const Duration(minutes: 10),
    this.minMovingSpeed = 0.7,
  });

  /// Roads are rarely straight; 1.3 is a common rule of thumb for towns.
  final double roadFactor;
  final Duration window;

  /// Below this (m/s) the person is waiting, not travelling.
  final double minMovingSpeed;

  final _recent = <LocationSample>[];

  void add(LocationSample s) {
    _recent.add(s);
    _recent.removeWhere((p) => s.recordedAt.difference(p.recordedAt) > window);
  }

  void reset() => _recent.clear();

  /// Road distance estimate in meters.
  double remainingMeters(LocationSample from, Trip trip) =>
      distanceInMeters(from.lat, from.lng, trip.destLat, trip.destLng) * roadFactor;

  /// Recent average speed in m/s, or null if we can't tell yet.
  double? recentSpeed() {
    if (_recent.length >= 2) {
      final span = _recent.last.recordedAt.difference(_recent.first.recordedAt).inSeconds;
      if (span >= 60) {
        var d = 0.0;
        for (var i = 1; i < _recent.length; i++) {
          final a = _recent[i - 1], b = _recent[i];
          d += distanceInMeters(a.lat, a.lng, b.lat, b.lng);
        }
        final v = d / span;
        if (v >= minMovingSpeed) return v;
      }
    }
    final last = _recent.isEmpty ? null : _recent.last.speed;
    return (last != null && last >= minMovingSpeed) ? last : null;
  }

  /// Seconds to cover [meters]. Without a measured speed it assumes town
  /// driving for longer trips and walking for short ones.
  Duration timeFor(double meters) {
    final v = recentSpeed() ?? (meters > 1500 ? 8.3 : 1.4);
    return Duration(seconds: (meters / v).round());
  }
}

sealed class TripAction {
  const TripAction();
}

class TripNoChange extends TripAction {
  const TripNoChange();
}

class TripProgressUpdate extends TripAction {
  const TripProgressUpdate({required this.etaAt, required this.remainingMeters});
  final DateTime etaAt;
  final double remainingMeters;
}

class TripArrived extends TripAction {
  const TripArrived();
}

class TripExpired extends TripAction {
  const TripExpired();
}

/// Decides, for each GPS fix during a trip, whether to publish a new ETA,
/// mark the trip arrived, or do nothing (to save writes).
class TripProgressTracker {
  TripProgressTracker({
    EtaEstimator? estimator,
    this.minWriteInterval = const Duration(minutes: 2),
    this.etaChangeThreshold = const Duration(minutes: 3),
    this.maxTripLength = const Duration(hours: 12),
  }) : estimator = estimator ?? EtaEstimator();

  final EtaEstimator estimator;
  final Duration minWriteInterval;
  final Duration etaChangeThreshold;

  /// A trip nobody finished (phone died, plans changed) ends on its own.
  final Duration maxTripLength;

  DateTime? _lastWriteAt;
  DateTime? _lastEta;

  void reset() {
    estimator.reset();
    _lastWriteAt = null;
    _lastEta = null;
  }

  TripAction onSample(Trip trip, LocationSample s) {
    if (!trip.isActive) return const TripNoChange();
    final started = trip.startedAt;
    if (started != null && s.recordedAt.difference(started) > maxTripLength) {
      return const TripExpired();
    }
    final straight = distanceInMeters(s.lat, s.lng, trip.destLat, trip.destLng);
    if (straight <= trip.arriveRadius + (s.accuracy ?? 0).clamp(0, 100)) {
      return const TripArrived();
    }

    estimator.add(s);
    final remaining = estimator.remainingMeters(s, trip);
    final eta = s.recordedAt.add(estimator.timeFor(remaining));

    final lastWrite = _lastWriteAt;
    final lastEta = _lastEta;
    final due =
        lastWrite == null ||
        s.recordedAt.difference(lastWrite) >= minWriteInterval ||
        (lastEta != null && eta.difference(lastEta).abs() >= etaChangeThreshold);
    if (!due) return const TripNoChange();
    _lastWriteAt = s.recordedAt;
    _lastEta = eta;
    return TripProgressUpdate(etaAt: eta, remainingMeters: remaining);
  }
}
