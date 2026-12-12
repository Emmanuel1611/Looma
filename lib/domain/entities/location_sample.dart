/// One GPS fix plus device context, as produced by the location tracker.
class LocationSample {
  const LocationSample({
    required this.lat,
    required this.lng,
    required this.recordedAt,
    this.accuracy,
    this.speed,
    this.heading,
    this.batteryLevel,
    this.isCharging = false,
  });

  final double lat;
  final double lng;
  final DateTime recordedAt;

  /// Horizontal accuracy radius in meters.
  final double? accuracy;

  /// Meters per second.
  final double? speed;
  final double? heading;

  /// 0-100.
  final int? batteryLevel;
  final bool isCharging;
}

/// The latest known position of a member, as shown on the live map.
/// Stored at `spaces/{id}/liveLocations/{uid}`.
class LiveLocation {
  const LiveLocation({
    required this.uid,
    required this.lat,
    required this.lng,
    this.accuracy,
    this.speed,
    this.batteryLevel,
    this.isCharging = false,
    this.profile,
    this.updatedAt,
  });

  final String uid;
  final double lat;
  final double lng;
  final double? accuracy;
  final double? speed;
  final int? batteryLevel;
  final bool isCharging;
  final String? profile;
  final DateTime? updatedAt;
}
