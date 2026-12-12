/// Accuracy levels the tracker can request. Mapped to the platform's
/// location priority in the service layer.
enum TrackingAccuracy { high, balanced, low }

/// A tracking configuration chosen from battery and motion state.
///
/// * [distanceFilterMeters] is passed to the OS so it doesn't wake us for
///   small moves, and is re-checked before every Firestore write.
/// * [minWriteInterval] caps writes when moving fast (e.g. driving).
/// * [heartbeat] refreshes the live doc while stationary so the partner sees
///   a recent "last seen" and battery level.
enum PowerProfile {
  high(
    accuracy: TrackingAccuracy.high,
    distanceFilterMeters: 25,
    updateInterval: Duration(seconds: 10),
    minWriteInterval: Duration(seconds: 20),
    heartbeat: Duration(minutes: 10),
  ),
  balanced(
    accuracy: TrackingAccuracy.balanced,
    distanceFilterMeters: 60,
    updateInterval: Duration(seconds: 30),
    minWriteInterval: Duration(seconds: 60),
    heartbeat: Duration(minutes: 15),
  ),
  saver(
    accuracy: TrackingAccuracy.low,
    distanceFilterMeters: 150,
    updateInterval: Duration(minutes: 2),
    minWriteInterval: Duration(minutes: 3),
    heartbeat: Duration(minutes: 30),
  );

  const PowerProfile({
    required this.accuracy,
    required this.distanceFilterMeters,
    required this.updateInterval,
    required this.minWriteInterval,
    required this.heartbeat,
  });

  final TrackingAccuracy accuracy;
  final int distanceFilterMeters;
  final Duration updateInterval;
  final Duration minWriteInterval;
  final Duration heartbeat;

  /// Picks the profile for the current device state.
  ///
  /// Charging always gets [high]. Otherwise battery drives the choice, and a
  /// stationary phone drops one level since it has nothing new to report.
  static PowerProfile select({
    required int? batteryLevel,
    required bool isCharging,
    required bool isStationary,
    bool isPowerSaveMode = false,
  }) {
    if (isCharging) return high;
    final level = batteryLevel ?? 100;
    if (level < 20 || isPowerSaveMode) return saver;
    if (level < 50) return isStationary ? saver : balanced;
    return isStationary ? balanced : high;
  }
}
