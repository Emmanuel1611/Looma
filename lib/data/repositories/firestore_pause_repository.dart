import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/firestore_paths.dart';
import '../../domain/entities/sharing_pause.dart';
import '../../domain/repositories/pause_repository.dart';
import '../mappers/firestore_mappers.dart';

class FirestorePauseRepository implements PauseRepository {
  FirestorePauseRepository(this._db);

  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _doc(String spaceId, String uid) =>
      _db.doc('${FirestorePaths.spacePauses(spaceId)}/$uid');

  @override
  Stream<List<SharingPause>> watchPauses(String spaceId) => _db
      .collection(FirestorePaths.spacePauses(spaceId))
      .snapshots()
      .map((q) => q.docs.map(pauseFromDoc).toList());

  @override
  Stream<SharingPause?> watchPause(String spaceId, String uid) =>
      _doc(spaceId, uid).snapshots().map((d) => d.exists ? pauseFromDoc(d) : null);

  @override
  Future<void> pause({required String spaceId, required String uid, DateTime? until}) =>
      _doc(spaceId, uid).set({
        'pausedAt': FieldValue.serverTimestamp(),
        'until': until == null ? null : Timestamp.fromDate(until),
      });

  @override
  Future<void> resume({required String spaceId, required String uid}) =>
      _doc(spaceId, uid).delete();
}
