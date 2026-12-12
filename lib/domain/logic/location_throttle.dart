import '../../core/geo.dart';
import '../entities/location_sample.dart';
import 'power_profile.dart';

enum WriteReason { firstFix, moved, heartbeat, batteryChanged }

class WriteDecision {
  const WriteDecision._(this.shouldWrite, this.reason, this.appendHistory);

  const WriteDecision.skip() : this._(false, null, false);
  const WriteDecision.write(WriteReason reason, {required bool appendHistory})
    : this._(true, reason, appendHistory);

  final bool shouldWrite;
  final WriteReason? reason;

  /// Breadcrumbs are only worth storing when the position meaningfully changed.
  final bool appendHistory;
}

/// Decides whether a new GPS fix is worth a Firestore write.
///
/// This is the main lever on Firebase cost and battery: the OS distance
/// filter cuts wake-ups, and this class cuts writes further by ignoring
/// jitter, poor fixes and over-frequent updates.
class LocationThrottle {
  LocationThrottle({this.maxAcceptedAccuracy = 100, this.batteryStep = 10});

  /// Fixes with a worse accuracy radius than this are ignored for movement.
  final double maxAcceptedAccuracy;

  /// Battery must move by this many points to justify a write on its own.
  final int batteryStep;

  LocationSample? _lastWritten;

  LocationSample? get lastWritten => _lastWritten;

  WriteDecision evaluate(LocationSample sample, PowerProfile profile) {
    final last = _lastWritten;
    if (last == null) {
      return const WriteDecision.write(WriteReason.firstFix, appendHistory: true);
    }

    final elapsed = sample.recordedAt.difference(last.recordedAt);
    final accurate = (sample.accuracy ?? 0) <= maxAcceptedAccuracy;
    final moved = distanceInMeters(last.lat, last.lng, sample.lat, sample.lng);

    // Movement must exceed both the profile filter and the fix's own error
    // radius, otherwise GPS drift while sitting still would count as movement.
    final threshold = [
      profile.distanceFilterMeters.toDouble(),
      sample.accuracy ?? 0,
    ].reduce((a, b) => a > b ? a : b);

    if (accurate && moved >= threshold && elapsed >= profile.minWriteInterval) {
      return const WriteDecision.write(WriteReason.moved, appendHistory: true);
    }
    if (elapsed >= profile.heartbeat) {
      return const WriteDecision.write(WriteReason.heartbeat, appendHistory: false);
    }
    final lastBattery = last.batteryLevel;
    final battery = sample.batteryLevel;
    if (lastBattery != null &&
        battery != null &&
        (lastBattery - battery).abs() >= batteryStep &&
        elapsed >= profile.minWriteInterval) {
      return const WriteDecision.write(WriteReason.batteryChanged, appendHistory: false);
    }
    return const WriteDecision.skip();
  }

  /// Call after a write succeeds so failed writes are retried next fix.
  void markWritten(LocationSample sample) => _lastWritten = sample;
}

/// Detects when the phone has stopped moving, so the tracker can drop to a
/// cheaper [PowerProfile].
class StationaryDetector {
  StationaryDetector({this.radiusMeters = 40, this.window = const Duration(minutes: 5)});

  final double radiusMeters;
  final Duration window;

  LocationSample? _anchor;

  bool update(LocationSample sample) {
    final anchor = _anchor;
    if (anchor == null ||
        distanceInMeters(anchor.lat, anchor.lng, sample.lat, sample.lng) > radiusMeters) {
      _anchor = sample;
      return false;
    }
    return sample.recordedAt.difference(anchor.recordedAt) >= window;
  }
}
