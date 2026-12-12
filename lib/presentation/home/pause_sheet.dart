import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/entities/check_in.dart';
import '../../domain/entities/sharing_pause.dart';
import '../providers.dart';
import '../widgets/async_view.dart';
import 'sharing_controller.dart';

/// My pause, if it's in effect right now.
SharingPause? myActivePause(WidgetRef ref) {
  final uid = ref.watch(authUidProvider).value;
  final now = DateTime.now();
  return ref
      .watch(pausesProvider)
      .value
      ?.where((p) => p.uid == uid && p.isActiveAt(now))
      .firstOrNull;
}

String _forHowLong(Duration? d) => switch (d) {
  null => 'Until they turn it back on',
  final d when d.inMinutes < 60 => 'For ${d.inMinutes} minutes',
  final d when d.inHours == 1 => 'For 1 hour',
  final d => 'For ${d.inHours} hours',
};

/// Choices behind the location button while sharing is on.
Future<void> showSharingSheet(BuildContext context, WidgetRef ref) async {
  final partner = ref.read(partnerProvider).value?.displayName ?? 'your partner';
  final choice = await showModalBottomSheet<Object>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: const Text('Pause sharing'),
            subtitle: Text('$partner sees that you paused and until when, but not where you are.'),
          ),
          for (final d in const [Duration(minutes: 30), Duration(hours: 1), Duration(hours: 2)])
            ListTile(
              leading: const Icon(Icons.pause_circle_outline),
              title: Text(_forHowLong(d).replaceFirst('For', 'Pause for')),
              onTap: () => Navigator.pop(c, d),
            ),
          ListTile(
            leading: const Icon(Icons.pause_circle_filled),
            title: const Text('Pause until I turn it back on'),
            onTap: () => Navigator.pop(c, 'open'),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.location_off),
            title: const Text('Stop sharing completely'),
            subtitle: const Text('Turns off background tracking and alerts on this phone'),
            onTap: () => Navigator.pop(c, 'stop'),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted || choice == null) return;
  try {
    switch (choice) {
      case 'stop':
        await ref.read(sharingControllerProvider.notifier).stop();
      case 'open':
        await pauseSharing(ref, null);
      case final Duration d:
        await pauseSharing(ref, d);
    }
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

Future<void> pauseSharing(WidgetRef ref, Duration? length) async {
  final uid = ref.read(authUidProvider).value!;
  final spaceId = ref.read(spaceProvider).value!.id;
  await ref
      .read(pauseRepositoryProvider)
      .pause(spaceId: spaceId, uid: uid, until: length == null ? null : DateTime.now().add(length));
  await ref
      .read(checkInRepositoryProvider)
      .create(
        spaceId: spaceId,
        uid: uid,
        type: CheckInType.sharingPaused,
        message: _forHowLong(length),
        batteryLevel: await ref.read(batterySourceProvider).level(),
      );
}

Future<void> resumeSharing(WidgetRef ref) async {
  final uid = ref.read(authUidProvider).value!;
  final spaceId = ref.read(spaceProvider).value!.id;
  await ref.read(pauseRepositoryProvider).resume(spaceId: spaceId, uid: uid);
  await ref
      .read(checkInRepositoryProvider)
      .create(
        spaceId: spaceId,
        uid: uid,
        type: CheckInType.sharingResumed,
        message: 'Resumed by hand',
        batteryLevel: await ref.read(batterySourceProvider).level(),
      );
}

/// "Paused until 6:30 PM" wording, in the reader's own time.
String pauseUntilText(BuildContext context, SharingPause p) {
  final until = p.until;
  if (until == null) return 'until turned back on';
  return 'until ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(until))}';
}

/// Banner on the map while my own sharing is paused.
class MyPauseBanner extends ConsumerWidget {
  const MyPauseBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = myActivePause(ref);
    if (p == null) return const SizedBox.shrink();
    return Card(
      elevation: 3,
      child: ListTile(
        leading: Icon(Icons.pause_circle_filled, color: Theme.of(context).colorScheme.primary),
        title: Text('Sharing paused ${pauseUntilText(context, p)}'),
        subtitle: const Text('Your partner can see that it\'s paused.'),
        trailing: FilledButton(
          onPressed: () => resumeSharing(ref).catchError((Object e) {
            if (context.mounted) showError(context, e);
          }),
          child: const Text('Resume'),
        ),
      ),
    );
  }
}
