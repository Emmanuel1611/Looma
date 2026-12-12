import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/firestore_paths.dart';
import '../../domain/entities/location_sample.dart';
import '../../domain/repositories/location_repository.dart';
import '../mappers/firestore_mappers.dart';

class FirestoreLocationRepository implements LocationRepository {
  FirestoreLocationRepository(this._db, {this.historyRetention = const Duration(days: 30)});

  final FirebaseFirestore _db;

  /// Written to `expireAt`; a Firestore TTL policy on that field deletes old
  /// breadcrumbs automatically (see firestore.indexes.json).
  final Duration historyRetention;

  @override
  Stream<List<LiveLocation>> watchLiveLocations(String spaceId) => _db
      .collection(FirestorePaths.spaceLiveLocations(spaceId))
      .snapshots()
      .map((q) => q.docs.map(liveLocationFromDoc).toList());

  @override
  Future<void> publish({
    required String spaceId,
    required String uid,
    required LocationSample sample,
    required String profile,
    required bool appendHistory,
  }) {
    final batch = _db.batch();
    batch.set(_db.doc('${FirestorePaths.spaceLiveLocations(spaceId)}/$uid'), {
      'lat': sample.lat,
      'lng': sample.lng,
      'accuracy': sample.accuracy,
      'speed': sample.speed,
      'heading': sample.heading,
      'batteryLevel': sample.batteryLevel,
      'isCharging': sample.isCharging,
      'profile': profile,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    if (appendHistory) {
      batch.set(_db.collection(FirestorePaths.spaceHistory(spaceId)).doc(), {
        'uid': uid,
        'lat': sample.lat,
        'lng': sample.lng,
        'accuracy': sample.accuracy,
        'speed': sample.speed,
        'batteryLevel': sample.batteryLevel,
        'recordedAt': Timestamp.fromDate(sample.recordedAt),
        'createdAt': FieldValue.serverTimestamp(),
        'expireAt': Timestamp.fromDate(sample.recordedAt.add(historyRetention)),
      });
    }
    return batch.commit();
  }

  @override
  Future<List<LocationSample>> recentHistory({
    required String spaceId,
    required String uid,
    int limit = 100,
  }) async {
    final q = await _db
        .collection(FirestorePaths.spaceHistory(spaceId))
        .where('uid', isEqualTo: uid)
        .orderBy('recordedAt', descending: true)
        .limit(limit)
        .get();
    return q.docs.map(historyFromDoc).toList();
  }
}
