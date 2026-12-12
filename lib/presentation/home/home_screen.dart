import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/entities/check_in.dart';
import '../../services/notification_service.dart';
import '../../services/partner_activity_watcher.dart';
import '../checkins/check_ins_screen.dart';
import '../history/history_screen.dart';
import '../lock/app_lock.dart';
import '../map/live_map_screen.dart';
import '../onboarding/permissions_screen.dart';
import '../places/places_screen.dart';
import '../profile/profile_photo.dart';
import '../providers.dart';
import '../sos/crash_detection_dialog.dart';
import '../sos/sos_button.dart';
import 'pause_sheet.dart';
import 'sharing_controller.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> with WidgetsBindingObserver {
  late int _tab = widget.initialTab;
  StreamSubscription<CheckIn>? _activity;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _listenToPartner();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _activity?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // User may have changed permissions in system Settings.
    if (state == AppLifecycleState.resumed) {
      ref.read(sharingControllerProvider.notifier).refresh();
    }
  }

  /// In-app banner for partner activity while the UI is open. The background
  /// isolate posts the same notification id, so there are no duplicates.
  void _listenToPartner() {
    final uid = ref.read(authUidProvider).value;
    final space = ref.read(spaceProvider).value;
    if (uid == null || space == null) return;
    _activity = PartnerActivityWatcher(ref.read(checkInRepositoryProvider))
        .watch(spaceId: space.id, myUid: uid)
        .listen((c) {
          final name = ref.read(partnerProvider).value?.displayName ?? 'Your partner';
          ref.read(notificationServiceProvider).showPartnerCheckIn(c, partnerName: name);
          if (!mounted) return;
          final (title, _) = NotificationService.describe(c, partnerName: name);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(title),
              action: SnackBarAction(label: 'View', onPressed: () => setState(() => _tab = 1)),
            ),
          );
        });
  }

  Future<void> _confirmLeave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Leave this space?'),
        content: const Text(
          'You will stop sharing your location and lose access to this space. '
          'Your partner will see that the space has ended.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Leave')),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(sharingControllerProvider.notifier).stop(announce: false);
    final uid = ref.read(authUidProvider).value!;
    final space = ref.read(spaceProvider).value!;
    await ref.read(spaceRepositoryProvider).leaveSpace(uid: uid, spaceId: space.id);
  }

  @override
  Widget build(BuildContext context) {
    final partner = ref.watch(partnerProvider).value;
    final sharing = ref.watch(sharingControllerProvider);
    final running = sharing.value?.running ?? false;
    final paused = running && myActivePause(ref) != null;

    return Scaffold(
      appBar: AppBar(
        title: Text(partner == null ? 'Looma' : 'You & ${partner.displayName}'),
        actions: [
          const SosButton(),
          IconButton(
            tooltip: paused
                ? 'Resume sharing'
                : running
                ? 'Pause or stop sharing'
                : 'Start sharing',
            icon: Icon(
              paused
                  ? Icons.pause_circle
                  : running
                  ? Icons.location_on
                  : Icons.location_off,
            ),
            color: paused
                ? Colors.orange
                : running
                ? Colors.green
                : null,
            onPressed: sharing.isLoading
                ? null
                : () {
                    if (paused) {
                      resumeSharing(ref);
                    } else if (running) {
                      showSharingSheet(context, ref);
                    } else {
                      Navigator.of(context)
                          .push(MaterialPageRoute<void>(builder: (_) => const PermissionsScreen()));
                    }
                  },
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              switch (v) {
                case 'lock':
                  await toggleAppLock(context, ref);
                case 'photo':
                  await editProfilePhoto(context, ref);
                case 'history':
                  await Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => const HistoryScreen()));
                case 'contact':
                  await editEmergencyContact(context, ref);
                case 'crash':
                  await editCrashDetection(context);
                case 'leave':
                  await _confirmLeave();
                case 'signout':
                  await ref.read(sharingControllerProvider.notifier).stop();
                  await ref.read(authRepositoryProvider).signOut();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'lock',
                child: Text(
                  (ref.read(appLockControllerProvider).value ?? false)
                      ? 'Turn off app lock'
                      : 'Lock with fingerprint',
                ),
              ),
              const PopupMenuItem(value: 'photo', child: Text('Profile photo')),
              const PopupMenuItem(value: 'history', child: Text('Location history')),
              const PopupMenuItem(value: 'contact', child: Text('Emergency contact')),
              const PopupMenuItem(value: 'crash', child: Text('Crash detection')),
              const PopupMenuItem(value: 'leave', child: Text('Leave space')),
              const PopupMenuItem(value: 'signout', child: Text('Sign out')),
            ],
          ),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: const [LiveMapScreen(), CheckInsScreen(), PlacesScreen()],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.map_outlined),
            selectedIcon: Icon(Icons.map),
            label: 'Map',
          ),
          NavigationDestination(
            icon: Icon(Icons.how_to_reg_outlined),
            selectedIcon: Icon(Icons.how_to_reg),
            label: 'Check-ins',
          ),
          NavigationDestination(
            icon: Icon(Icons.place_outlined),
            selectedIcon: Icon(Icons.place),
            label: 'Places',
          ),
        ],
      ),
    );
  }
}
