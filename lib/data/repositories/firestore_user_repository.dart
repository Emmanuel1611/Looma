import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/firestore_paths.dart';
import '../../domain/entities/app_user.dart';
import '../../domain/repositories/user_repository.dart';
import '../mappers/firestore_mappers.dart';

class FirestoreUserRepository implements UserRepository {
  FirestoreUserRepository(this._db);

  final FirebaseFirestore _db;

  @override
  Stream<AppUser?> watchUser(String uid) =>
      _db.doc(FirestorePaths.user(uid)).snapshots().map((s) => s.exists ? userFromDoc(s) : null);

  @override
  Future<void> ensureProfile(AppUser user) async {
    final snap = await _db.doc(FirestorePaths.user(user.uid)).get();
    if (!snap.exists) await createProfile(user);
  }

  @override
  Future<void> setPhoto(String uid, String? photoData) => _db.doc(FirestorePaths.user(uid)).update({
    'photoData': photoData ?? FieldValue.delete(),
    'updatedAt': FieldValue.serverTimestamp(),
  });

  @override
  Future<void> createProfile(AppUser user) =>
      // Field set must match the `users` create rule exactly.
      _db.doc(FirestorePaths.user(user.uid)).set({
        'displayName': user.displayName,
        'email': user.email,
        'photoUrl': user.photoUrl,
        'spaceId': null,
        'createdAt': FieldValue.serverTimestamp(),
      });
}
