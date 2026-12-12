import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/firestore_paths.dart';
import '../../domain/entities/check_in.dart';
import '../../domain/repositories/check_in_repository.dart';
import '../mappers/firestore_mappers.dart';

class FirestoreCheckInRepository implements CheckInRepository {
  FirestoreCheckInRepository(this._db);

  final FirebaseFirestore _db;

  @override
  Stream<List<CheckIn>> watchCheckIns(String spaceId, {int limit = 50}) => _db
      .collection(FirestorePaths.spaceCheckIns(spaceId))
      .orderBy('createdAt', descending: true)
      .limit(limit)
      .snapshots()
      .map((q) => q.docs.map(checkInFromDoc).toList());

  @override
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
  }) {
    final trimmed = message?.trim();
    return _db.collection(FirestorePaths.spaceCheckIns(spaceId)).add({
      'uid': uid,
      'type': type.name,
      'message': (trimmed == null || trimmed.isEmpty)
          ? null
          : trimmed.substring(0, trimmed.length.clamp(0, 280)),
      'placeId': placeId,
      'placeName': placeName,
      'lat': lat,
      'lng': lng,
      'batteryLevel': batteryLevel,
      'createdAt': FieldValue.serverTimestamp(),
      'acknowledgedAt': null,
      'acknowledgedBy': null,
    });
  }

  @override
  Future<void> acknowledge({
    required String spaceId,
    required String checkInId,
    required String uid,
  }) => _db.doc('${FirestorePaths.spaceCheckIns(spaceId)}/$checkInId').update({
    'acknowledgedAt': FieldValue.serverTimestamp(),
    'acknowledgedBy': uid,
  });
}
