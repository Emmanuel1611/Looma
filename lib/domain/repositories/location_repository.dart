import '../entities/location_sample.dart';

abstract interface class LocationRepository {
  Stream<List<LiveLocation>> watchLiveLocations(String spaceId);

  /// Overwrites the member's live doc and, when [appendHistory] is true,
  /// appends a breadcrumb in the same batch.
  Future<void> publish({
    required String spaceId,
    required String uid,
    required LocationSample sample,
    required String profile,
    required bool appendHistory,
  });

  Future<List<LocationSample>> recentHistory({
    required String spaceId,
    required String uid,
    int limit = 100,
  });
}
