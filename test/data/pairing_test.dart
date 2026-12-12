import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:looma/core/failures.dart';
import 'package:looma/data/repositories/firestore_space_repository.dart';
import 'package:looma/domain/entities/space.dart';

/// Exercises the pairing transaction logic. Security-rule enforcement is
/// covered separately by test/rules (Firestore emulator).
void main() {
  late FakeFirebaseFirestore db;
  late FirestoreSpaceRepository repo;

  setUp(() async {
    db = FakeFirebaseFirestore();
    repo = FirestoreSpaceRepository(db);
    for (final u in ['alice', 'bob', 'eve']) {
      await db.doc('users/$u').set({'displayName': u, 'spaceId': null});
    }
  });

  test('create invite opens a pending space and an invite doc', () async {
    final space = await repo.createInvite('alice');
    expect(space.status, SpaceStatus.pending);
    expect(space.inviteCode, matches(RegExp(r'^\d{6}$')));
    final invite = await db.doc('inviteCodes/${space.inviteCode}').get();
    expect(invite['spaceId'], space.id);
    expect((await db.doc('users/alice').get())['spaceId'], space.id);
  });

  test('creating again rotates the code on the same space', () async {
    final first = await repo.createInvite('alice');
    final second = await repo.createInvite('alice');
    expect(second.id, first.id);
    expect(second.inviteCode, isNot(first.inviteCode));
    expect((await db.doc('inviteCodes/${first.inviteCode}').get()).exists, isFalse);
  });

  test('partner joins with the code; the code is consumed', () async {
    final space = await repo.createInvite('alice');
    final joined = await repo.joinWithCode(uid: 'bob', code: space.inviteCode!);
    expect(joined, space.id);
    final doc = await db.doc('spaces/${space.id}').get();
    expect(doc['memberIds'], ['alice', 'bob']);
    expect(doc['status'], 'active');
    expect((await db.doc('inviteCodes/${space.inviteCode}').get()).exists, isFalse);
    expect((await db.doc('users/bob').get())['spaceId'], space.id);

    await expectLater(
      repo.joinWithCode(uid: 'eve', code: space.inviteCode!),
      throwsA(isA<LoomaFailure>()),
    );
  });

  test('joining discards the joiner\'s own pending invite', () async {
    final alice = await repo.createInvite('alice');
    final bobsOwn = await repo.createInvite('bob');
    await repo.joinWithCode(uid: 'bob', code: alice.inviteCode!);
    expect((await db.doc('spaces/${bobsOwn.id}').get()).exists, isFalse);
    expect((await db.doc('inviteCodes/${bobsOwn.inviteCode}').get()).exists, isFalse);
  });

  test('rejects own code, malformed and expired codes', () async {
    final space = await repo.createInvite('alice');
    await expectLater(
      repo.joinWithCode(uid: 'alice', code: space.inviteCode!),
      throwsA(isA<LoomaFailure>()),
    );
    await expectLater(repo.joinWithCode(uid: 'bob', code: '12'), throwsA(isA<LoomaFailure>()));
    await db.doc('inviteCodes/${space.inviteCode}').update({
      'expiresAt': DateTime.now().subtract(const Duration(minutes: 1)),
    });
    await expectLater(
      repo.joinWithCode(uid: 'bob', code: space.inviteCode!),
      throwsA(isA<LoomaFailure>()),
    );
  });

  test('already-paired users cannot create or join', () async {
    final space = await repo.createInvite('alice');
    await repo.joinWithCode(uid: 'bob', code: space.inviteCode!);
    await expectLater(repo.createInvite('bob'), throwsA(isA<LoomaFailure>()));
  });

  test('leaving ends the space for both', () async {
    final space = await repo.createInvite('alice');
    await repo.joinWithCode(uid: 'bob', code: space.inviteCode!);
    await repo.leaveSpace(uid: 'bob', spaceId: space.id);
    final doc = await db.doc('spaces/${space.id}').get();
    expect(doc['memberIds'], ['alice']);
    expect(doc['status'], 'ended');
    expect((await db.doc('users/bob').get())['spaceId'], isNull);
  });
}
