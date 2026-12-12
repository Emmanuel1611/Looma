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

  /// One member's breadcrumbs with `from <= recordedAt < to`, oldest first.
  Future<List<LocationSample>> historyBetween({
    required String spaceId,
    required String uid,
    required DateTime from,
    required DateTime to,
    int limit = 3000,
  });

  /// Deletes up to [maxPoints] of the member's own breadcrumbs recorded
  /// before [before]. Returns how many were deleted.
  Future<int> deleteHistoryBefore({
    required String spaceId,
    required String uid,
    required DateTime before,
    int maxPoints = 2000,
  });
}
