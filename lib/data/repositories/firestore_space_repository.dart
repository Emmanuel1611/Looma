import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/failures.dart';
import '../../core/firestore_paths.dart';
import '../../domain/entities/space.dart';
import '../../domain/logic/invite_code.dart';
import '../../domain/repositories/space_repository.dart';
import '../mappers/firestore_mappers.dart';

/// Pairing lives here. Every write below is shaped to satisfy a specific
/// branch of `firestore.rules` (see docs/SECURITY_RULES.md):
///
/// * create   -> `spaces` create + `inviteCodes` create (cross-checked with getAfter)
/// * rotate   -> `spaces` isRotatingCode + `inviteCodes` delete by creator
/// * join     -> `spaces` isJoining + `inviteCodes` delete by joiner
/// * leave    -> `spaces` isLeaving
class FirestoreSpaceRepository implements SpaceRepository {
  FirestoreSpaceRepository(this._db, {this.maxCodeAttempts = 5});

  final FirebaseFirestore _db;
  final int maxCodeAttempts;

  DocumentReference<Json> _space(String id) => _db.doc(FirestorePaths.space(id));
  DocumentReference<Json> _invite(String code) => _db.doc(FirestorePaths.invite(code));
  DocumentReference<Json> _user(String uid) => _db.doc(FirestorePaths.user(uid));

  @override
  Stream<Space?> watchSpace(String spaceId) =>
      _space(spaceId)
          .snapshots()
          .map((s) => s.exists ? spaceFromDoc(s) : null)
          // After leaving, reads are denied by the rules: treat as "no space".
          .handleError((Object _) {}, test: (e) => e is FirebaseException);

  @override
  Future<Space> createInvite(String uid) async {
    for (var attempt = 0; attempt < maxCodeAttempts; attempt++) {
      final code = InviteCode.generate();
      final result = await _db.runTransaction<Space?>((tx) async {
        // ---- reads (all reads must precede writes in a transaction) ----
        final inviteSnap = await tx.get(_invite(code));
        if (inviteSnap.exists) return null; // collision: try another code

        final me = await tx.get(_user(uid));
        if (!me.exists) throw const LoomaFailure('Profile not found');
        final currentSpaceId = me.data()!['spaceId'] as String?;

        Space? current;
        if (currentSpaceId != null) {
          final snap = await tx.get(_space(currentSpaceId));
          if (snap.exists) current = spaceFromDoc(snap);
        }

        final expiresAt = Timestamp.fromDate(DateTime.now().add(InviteCode.inviteTtl));

        if (current != null && current.isActive) {
          throw const LoomaFailure('You are already paired.');
        }

        // ---- rotate the code on my existing pending space ----
        if (current != null && current.status == SpaceStatus.pending && current.createdBy == uid) {
          if (current.inviteCode != null) {
            tx.delete(_invite(current.inviteCode!));
          }
          tx.set(_invite(code), {
            'spaceId': current.id,
            'createdBy': uid,
            'createdAt': FieldValue.serverTimestamp(),
            'expiresAt': expiresAt,
          });
          tx.update(_space(current.id), {'inviteCode': code, 'inviteExpiresAt': expiresAt});
          return Space(
            id: current.id,
            memberIds: current.memberIds,
            createdBy: uid,
            status: SpaceStatus.pending,
            inviteCode: code,
            inviteExpiresAt: expiresAt.toDate(),
          );
        }

        // ---- open a brand new pending space ----
        final spaceRef = _db.collection(FirestorePaths.spaces).doc();
        tx.set(spaceRef, {
          'memberIds': [uid],
          'createdBy': uid,
          'createdAt': FieldValue.serverTimestamp(),
          'status': SpaceStatus.pending.name,
          'inviteCode': code,
          'inviteExpiresAt': expiresAt,
        });
        tx.set(_invite(code), {
          'spaceId': spaceRef.id,
          'createdBy': uid,
          'createdAt': FieldValue.serverTimestamp(),
          'expiresAt': expiresAt,
        });
        tx.update(_user(uid), {'spaceId': spaceRef.id, 'updatedAt': FieldValue.serverTimestamp()});
        return Space(
          id: spaceRef.id,
          memberIds: [uid],
          createdBy: uid,
          status: SpaceStatus.pending,
          inviteCode: code,
          inviteExpiresAt: expiresAt.toDate(),
        );
      });
      if (result != null) return result;
    }
    throw const LoomaFailure('Could not generate a unique code. Try again.');
  }

  @override
  Future<String> joinWithCode({required String uid, required String code}) async {
    final normalized = InviteCode.normalize(code);
    if (!InviteCode.isValid(normalized)) {
      throw const LoomaFailure('Enter the 6-digit code from your partner.');
    }

    try {
      return await _db.runTransaction<String>((tx) async {
        // ---- reads ----
        final inviteRef = _invite(normalized);
        final invite = await tx.get(inviteRef);
        if (!invite.exists) {
          throw const LoomaFailure('That code is invalid or was already used.');
        }
        final data = invite.data()!;
        final spaceId = data['spaceId'] as String;
        final expiresAt = (data['expiresAt'] as Timestamp).toDate();
        if (data['createdBy'] == uid) {
          throw const LoomaFailure('That is your own code. Share it with your partner.');
        }
        if (expiresAt.isBefore(DateTime.now())) {
          throw const LoomaFailure('That code has expired. Ask for a new one.');
        }

        final me = await tx.get(_user(uid));
        final oldSpaceId = me.data()?['spaceId'] as String?;
        Space? oldSpace;
        if (oldSpaceId != null && oldSpaceId != spaceId) {
          final snap = await tx.get(_space(oldSpaceId));
          if (snap.exists) oldSpace = spaceFromDoc(snap);
        }
        if (oldSpace != null && oldSpace.isActive) {
          throw const LoomaFailure('Leave your current space before joining another.');
        }

        // ---- writes ----
        // If I had opened my own invite while waiting, discard it.
        if (oldSpace != null &&
            oldSpace.status == SpaceStatus.pending &&
            oldSpace.createdBy == uid) {
          if (oldSpace.inviteCode != null) {
            tx.delete(_invite(oldSpace.inviteCode!));
          }
          tx.delete(_space(oldSpace.id));
        }

        // `isJoining` in the rules: memberIds grows by exactly me, status
        // flips to active, and the invite must be gone after this commit.
        tx.update(_space(spaceId), {
          'memberIds': FieldValue.arrayUnion([uid]),
          'status': SpaceStatus.active.name,
          'inviteCode': null,
          'inviteExpiresAt': null,
          'pairedAt': FieldValue.serverTimestamp(),
        });
        tx.delete(inviteRef);
        tx.update(_user(uid), {'spaceId': spaceId, 'updatedAt': FieldValue.serverTimestamp()});
        return spaceId;
      });
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        // Rules rejected it: space already full, or the code was consumed
        // between our read and the commit.
        throw const LoomaFailure('That code can no longer be used.');
      }
      rethrow;
    }
  }

  @override
  Future<void> leaveSpace({required String uid, required String spaceId}) async {
    final snap = await _space(spaceId).get();
    final batch = _db.batch();
    if (snap.exists) {
      final space = spaceFromDoc(snap);
      if (space.status == SpaceStatus.pending && space.createdBy == uid) {
        // Nobody joined yet: cancel the invite entirely.
        if (space.inviteCode != null) batch.delete(_invite(space.inviteCode!));
        batch.delete(_space(spaceId));
      } else if (space.memberIds.contains(uid)) {
        batch.delete(_db.doc('${FirestorePaths.spaceLiveLocations(spaceId)}/$uid'));
        batch.update(_space(spaceId), {
          'memberIds': FieldValue.arrayRemove([uid]),
          'status': SpaceStatus.ended.name,
          'endedAt': FieldValue.serverTimestamp(),
        });
      }
    }
    batch.update(_user(uid), {'spaceId': null, 'updatedAt': FieldValue.serverTimestamp()});
    await batch.commit();
  }
}
