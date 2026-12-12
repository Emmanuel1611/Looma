enum CheckInType {
  /// User tapped "Check in".
  manual,

  /// Automatically created when entering a saved place.
  arrival,

  /// Automatically created when leaving a saved place.
  departure,

  /// User asked their partner to check in.
  request,
}

/// An accountability ping. Stored at `spaces/{id}/checkIns/{checkInId}`.
class CheckIn {
  const CheckIn({
    required this.id,
    required this.uid,
    required this.type,
    this.message,
    this.placeId,
    this.placeName,
    this.lat,
    this.lng,
    this.batteryLevel,
    this.createdAt,
    this.acknowledgedAt,
    this.acknowledgedBy,
  });

  final String id;
  final String uid;
  final CheckInType type;
  final String? message;
  final String? placeId;
  final String? placeName;
  final double? lat;
  final double? lng;
  final int? batteryLevel;
  final DateTime? createdAt;
  final DateTime? acknowledgedAt;
  final String? acknowledgedBy;

  bool get isAcknowledged => acknowledgedAt != null;
}
