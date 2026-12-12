import '../entities/trip.dart';

abstract interface class TripRepository {
  Stream<List<Trip>> watchTrips(String spaceId);
  Stream<Trip?> watchTrip(String spaceId, String uid);

  Future<void> start({
    required String spaceId,
    required String uid,
    required String destName,
    required double destLat,
    required double destLng,
    required double arriveRadius,
    String? destPlaceId,
    DateTime? etaAt,
    double? remainingMeters,
  });

  Future<void> updateProgress({
    required String spaceId,
    required String uid,
    required DateTime etaAt,
    required double remainingMeters,
  });

  Future<void> finish({required String spaceId, required String uid, required TripStatus status});
}
