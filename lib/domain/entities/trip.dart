enum TripStatus { active, arrived, cancelled }

/// "I'm heading to X": one per member, at `spaces/{id}/trips/{uid}`.
/// Starting a new trip overwrites the old one.
class Trip {
  const Trip({
    required this.uid,
    required this.destName,
    required this.destLat,
    required this.destLng,
    required this.arriveRadius,
    required this.status,
    this.destPlaceId,
    this.startedAt,
    this.etaAt,
    this.remainingMeters,
    this.updatedAt,
    this.endedAt,
  });

  final String uid;
  final String destName;
  final double destLat;
  final double destLng;

  /// Within this many meters of the destination counts as arrived.
  final double arriveRadius;
  final TripStatus status;
  final String? destPlaceId;
  final DateTime? startedAt;
  final DateTime? etaAt;
  final double? remainingMeters;
  final DateTime? updatedAt;
  final DateTime? endedAt;

  bool get isActive => status == TripStatus.active;
}
