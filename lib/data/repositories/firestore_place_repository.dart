import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/firestore_paths.dart';
import '../../domain/entities/saved_place.dart';
import '../../domain/repositories/place_repository.dart';
import '../mappers/firestore_mappers.dart';

class FirestorePlaceRepository implements PlaceRepository {
  FirestorePlaceRepository(this._db);

  final FirebaseFirestore _db;

  @override
  Stream<List<SavedPlace>> watchPlaces(String spaceId) => _db
      .collection(FirestorePaths.spacePlaces(spaceId))
      .orderBy('name')
      .snapshots()
      .map((q) => q.docs.map(placeFromDoc).toList());

  @override
  Future<void> addPlace({
    required String spaceId,
    required String uid,
    required String name,
    required double lat,
    required double lng,
    required double radiusMeters,
  }) => _db.collection(FirestorePaths.spacePlaces(spaceId)).add({
    'name': name.trim(),
    'lat': lat,
    'lng': lng,
    'radiusMeters': radiusMeters.clamp(SavedPlace.minRadius, SavedPlace.maxRadius).toDouble(),
    'createdBy': uid,
    'createdAt': FieldValue.serverTimestamp(),
  });

  @override
  Future<void> deletePlace({required String spaceId, required String placeId}) =>
      _db.doc('${FirestorePaths.spacePlaces(spaceId)}/$placeId').delete();
}
