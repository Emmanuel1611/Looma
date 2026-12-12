import '../entities/space.dart';

abstract interface class SpaceRepository {
  Stream<Space?> watchSpace(String spaceId);

  /// Creates a pending space owned by [uid] with a fresh 6-digit invite code.
  /// If [uid] already has a pending space, rotates its code instead.
  Future<Space> createInvite(String uid);

  /// Joins the pending space behind [code] in a single transaction.
  Future<String> joinWithCode({required String uid, required String code});

  /// Removes [uid] from the space and ends it for both members.
  Future<void> leaveSpace({required String uid, required String spaceId});
}
