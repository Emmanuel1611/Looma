enum CheckInType {
  /// User tapped "Check in".
  manual,

  /// Automatically created when entering a saved place.
  arrival,

  /// Automatically created when leaving a saved place.
  departure,

  /// User asked their partner to check in.
  request,

  /// Emergency: user held the SOS button.
  sos,

  /// Automatic: battery dropped below the low-battery threshold.
  lowBattery,

  /// User turned location sharing off from the app.
  sharingStopped,

  /// Automatic: the phone's GPS was turned off or location permission revoked.
  locationOff,

  /// User started sharing a trip ("Heading to Home, about 20 min").
  tripStarted,

  /// Automatic: the shared trip reached its destination.
  tripArrived,

  /// User paused sharing for a while; the message says for how long.
  sharingPaused,

  /// Sharing came back after a pause (by hand or when the time ran out).
  sharingResumed,

  /// A one-tap message such as "On my way" or "Glad you made it ❤️".
  quickMessage,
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
