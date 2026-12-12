import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:looma/data/repositories/firebase_auth_repository.dart';
import 'package:looma/data/repositories/firestore_user_repository.dart';
import 'package:looma/domain/entities/app_user.dart';

void main() {
  test('ensureProfile creates once and never overwrites', () async {
    final db = FakeFirebaseFirestore();
    final repo = FirestoreUserRepository(db);
    await repo.ensureProfile(const AppUser(uid: 'u1', displayName: 'Ann'));
    await db.doc('users/u1').update({'spaceId': 's1'});
    await repo.ensureProfile(const AppUser(uid: 'u1', displayName: 'Changed'));
    final doc = await db.doc('users/u1').get();
    expect(doc['displayName'], 'Ann');
    expect(doc['spaceId'], 's1');
  });

  test('profile name falls back to email and respects the 50-char rule', () {
    expect(FirebaseAuthRepository.profileName('  Amara N ', null), 'Amara N');
    expect(FirebaseAuthRepository.profileName(null, 'emma@x.com'), 'emma');
    expect(FirebaseAuthRepository.profileName('', ''), 'Looma user');
    expect(FirebaseAuthRepository.profileName('x' * 80, null).length, 50);
  });

  test('setPhoto stores and removes the photo, and the mapper reads it', () async {
    final db = FakeFirebaseFirestore();
    final repo = FirestoreUserRepository(db);
    await repo.createProfile(const AppUser(uid: 'u1', displayName: 'Ann'));
    await repo.setPhoto('u1', 'aGk=');
    expect((await repo.watchUser('u1').first)!.photoData, 'aGk=');
    await repo.setPhoto('u1', null);
    final doc = await db.doc('users/u1').get();
    expect(doc.data()!.containsKey('photoData'), isFalse);
    expect((await repo.watchUser('u1').first)!.photoData, isNull);
  });
}
