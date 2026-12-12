import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/firestore_paths.dart';
import '../../domain/entities/trip.dart';
import '../../domain/repositories/trip_repository.dart';
import '../mappers/firestore_mappers.dart';

class FirestoreTripRepository implements TripRepository {
  FirestoreTripRepository(this._db);

  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _doc(String spaceId, String uid) =>
      _db.doc('${FirestorePaths.spaceTrips(spaceId)}/$uid');

  @override
  Stream<List<Trip>> watchTrips(String spaceId) => _db
      .collection(FirestorePaths.spaceTrips(spaceId))
      .snapshots()
      .map((q) => q.docs.map(tripFromDoc).toList());

  @override
  Stream<Trip?> watchTrip(String spaceId, String uid) =>
      _doc(spaceId, uid).snapshots().map((d) => d.exists ? tripFromDoc(d) : null);

  @override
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
  }) => _doc(spaceId, uid).set({
    'destName': destName,
    'destLat': destLat,
    'destLng': destLng,
    'arriveRadius': arriveRadius,
    'destPlaceId': destPlaceId,
    'status': TripStatus.active.name,
    'startedAt': FieldValue.serverTimestamp(),
    'etaAt': etaAt == null ? null : Timestamp.fromDate(etaAt),
    'remainingMeters': remainingMeters,
    'updatedAt': FieldValue.serverTimestamp(),
    'endedAt': null,
  });

  @override
  Future<void> updateProgress({
    required String spaceId,
    required String uid,
    required DateTime etaAt,
    required double remainingMeters,
  }) => _doc(spaceId, uid).update({
    'etaAt': Timestamp.fromDate(etaAt),
    'remainingMeters': remainingMeters,
    'updatedAt': FieldValue.serverTimestamp(),
  });

  @override
  Future<void> finish({required String spaceId, required String uid, required TripStatus status}) =>
      _doc(spaceId, uid).update({
        'status': status.name,
        'updatedAt': FieldValue.serverTimestamp(),
        'endedAt': FieldValue.serverTimestamp(),
      });
}
