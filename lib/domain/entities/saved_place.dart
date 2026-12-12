/// A geofence shared by the couple. Stored at `spaces/{id}/places/{placeId}`.
class SavedPlace {
  const SavedPlace({
    required this.id,
    required this.name,
    required this.lat,
    required this.lng,
    required this.radiusMeters,
    required this.createdBy,
  });

  static const minRadius = 50.0;
  static const maxRadius = 5000.0;

  final String id;
  final String name;
  final double lat;
  final double lng;
  final double radiusMeters;
  final String createdBy;
}
