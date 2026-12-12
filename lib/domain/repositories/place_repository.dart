import '../entities/saved_place.dart';

abstract interface class PlaceRepository {
  Stream<List<SavedPlace>> watchPlaces(String spaceId);
  Future<void> addPlace({
    required String spaceId,
    required String uid,
    required String name,
    required double lat,
    required double lng,
    required double radiusMeters,
  });
  Future<void> deletePlace({required String spaceId, required String placeId});
}
