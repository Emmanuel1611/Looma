import '../entities/sharing_pause.dart';

abstract interface class PauseRepository {
  Stream<List<SharingPause>> watchPauses(String spaceId);
  Stream<SharingPause?> watchPause(String spaceId, String uid);

  /// [until] null pauses until [resume] is called.
  Future<void> pause({required String spaceId, required String uid, DateTime? until});
  Future<void> resume({required String spaceId, required String uid});
}
