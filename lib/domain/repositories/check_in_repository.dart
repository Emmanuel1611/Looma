import '../entities/check_in.dart';

abstract interface class CheckInRepository {
  Stream<List<CheckIn>> watchCheckIns(String spaceId, {int limit = 50});

  Future<void> create({
    required String spaceId,
    required String uid,
    required CheckInType type,
    String? message,
    String? placeId,
    String? placeName,
    double? lat,
    double? lng,
    int? batteryLevel,
  });

  Future<void> acknowledge({
    required String spaceId,
    required String checkInId,
    required String uid,
  });
}
