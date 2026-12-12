import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';

/// Pairing actions. State is the in-flight operation (AsyncLoading) or the
/// last error; the resulting space arrives through [spaceProvider].
class PairingController extends AsyncNotifier<void> {
  @override
  Future<void> build() async {}

  String get _uid {
    final uid = ref.read(authUidProvider).value;
    if (uid == null) throw StateError('Not signed in');
    return uid;
  }

  Future<void> createInvite() => _run(() => ref.read(spaceRepositoryProvider).createInvite(_uid));

  Future<void> join(String code) =>
      _run(() => ref.read(spaceRepositoryProvider).joinWithCode(uid: _uid, code: code));

  Future<void> cancelInvite(String spaceId) =>
      _run(() => ref.read(spaceRepositoryProvider).leaveSpace(uid: _uid, spaceId: spaceId));

  Future<void> _run(Future<Object?> Function() op) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      await op();
    });
  }
}

final pairingControllerProvider = AsyncNotifierProvider<PairingController, void>(
  PairingController.new,
);
