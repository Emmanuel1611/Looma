import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/check_in.dart';
import '../../services/permission_service.dart';
import '../providers.dart';

enum SharingBlocker { none, locationServiceOff, noLocation, noBackgroundLocation }

/// Whether the background tracker is running, plus what (if anything) is
/// stopping it from starting.
class SharingState {
  const SharingState({required this.running, this.blocker = SharingBlocker.none});

  final bool running;
  final SharingBlocker blocker;
}

class SharingController extends AsyncNotifier<SharingState> {
  PermissionService get _perms => ref.read(permissionServiceProvider);

  @override
  Future<SharingState> build() async => _evaluate();

  Future<SharingState> _evaluate() async {
    final running = await ref.read(backgroundServiceProvider).isRunning();
    if (!await _perms.isLocationServiceEnabled()) {
      return SharingState(running: running, blocker: SharingBlocker.locationServiceOff);
    }
    return switch (await _perms.locationAccess()) {
      LocationAccess.denied => SharingState(running: running, blocker: SharingBlocker.noLocation),
      LocationAccess.foregroundOnly => SharingState(
        running: running,
        blocker: SharingBlocker.noBackgroundLocation,
      ),
      LocationAccess.always => SharingState(running: running),
    };
  }

  Future<void> refresh() async => state = AsyncData(await _evaluate());

  /// Runs the permission ladder, then starts the foreground service.
  Future<void> start() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      await ref.read(notificationServiceProvider).requestPermission();
      var access = await _perms.locationAccess();
      if (access == LocationAccess.denied) access = await _perms.requestForeground();
      if (access == LocationAccess.foregroundOnly) access = await _perms.requestBackground();
      if (access == LocationAccess.denied) return _evaluate();
      // Foreground-only still works while the app is open; "always" is
      // required for the service to keep tracking after it's closed.
      await ref.read(backgroundServiceProvider).start();
      return _evaluate();
    });
  }

  /// Stops the tracker. With [announce], the partner gets a "stopped
  /// sharing" check-in so the silence isn't mistaken for something worse.
  Future<void> stop({bool announce = true}) async {
    final wasRunning = await ref.read(backgroundServiceProvider).isRunning();
    if (announce && wasRunning) await _announceStop();
    await ref.read(backgroundServiceProvider).stop();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await refresh();
  }

  Future<void> _announceStop() async {
    final uid = ref.read(authUidProvider).value;
    final space = ref.read(spaceProvider).value;
    if (uid == null || space == null || !space.isActive) return;
    try {
      await ref
          .read(checkInRepositoryProvider)
          .create(
            spaceId: space.id,
            uid: uid,
            type: CheckInType.sharingStopped,
            batteryLevel: await ref.read(batterySourceProvider).level(),
          )
          .timeout(const Duration(seconds: 5));
    } on Object {
      // Offline: Firestore keeps the write queued; never block stopping.
    }
  }
}

final sharingControllerProvider = AsyncNotifierProvider<SharingController, SharingState>(
  SharingController.new,
);
