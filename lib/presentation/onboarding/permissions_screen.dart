import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../home/sharing_controller.dart';
import '../providers.dart';

/// Explains *why* before asking, which Google Play policy requires for
/// background location ("prominent disclosure"), then runs the ladder.
class PermissionsScreen extends ConsumerWidget {
  const PermissionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sharing = ref.watch(sharingControllerProvider);
    final perms = ref.read(permissionServiceProvider);
    final theme = Theme.of(context);

    Future<void> start() async {
      await ref.read(sharingControllerProvider.notifier).start();
      final s = ref.read(sharingControllerProvider).value;
      if (context.mounted && s?.running == true) Navigator.of(context).pop();
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Share your location')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('How Looma uses your location', style: theme.textTheme.titleLarge),
          const SizedBox(height: 12),
          const _Point(
            icon: Icons.people,
            text: 'Only your partner can see it. Your space is private to the two of you.',
          ),
          const _Point(
            icon: Icons.nightlight_round,
            text:
                'Looma collects location in the background, even when the app is '
                'closed, so your partner sees where you are and gets arrival alerts.',
          ),
          const _Point(
            icon: Icons.battery_charging_full,
            text: 'Updates are sent only when you move, and less often when your battery is low.',
          ),
          const _Point(
            icon: Icons.notifications_active,
            text: 'A notification stays visible whenever sharing is on. Pause it any time.',
          ),
          const SizedBox(height: 16),
          const Text(
            'On the next screens, choose "While using the app", then '
            '"Allow all the time" in Settings.',
          ),
          const SizedBox(height: 24),
          if (sharing.value?.blocker == SharingBlocker.locationServiceOff)
            const Card(
              child: ListTile(
                leading: Icon(Icons.gps_off),
                title: Text('Location is turned off on this phone'),
                subtitle: Text('Turn on Location in quick settings, then try again.'),
              ),
            ),
          if (sharing.value?.blocker == SharingBlocker.noBackgroundLocation)
            Card(
              child: ListTile(
                leading: const Icon(Icons.warning_amber),
                title: const Text('"Allow all the time" is not enabled'),
                subtitle: const Text('Sharing will stop when the app is closed.'),
                trailing: TextButton(onPressed: perms.openSettings, child: const Text('Settings')),
              ),
            ),
          FilledButton.icon(
            onPressed: sharing.isLoading ? null : start,
            icon: const Icon(Icons.location_on),
            label: const Text('Start sharing'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () async {
              if (!await perms.isIgnoringBatteryOptimizations()) {
                await perms.requestIgnoreBatteryOptimizations();
              }
            },
            child: const Text('Keep Looma running (disable battery optimisation)'),
          ),
        ],
      ),
    );
  }
}

class _Point extends StatelessWidget {
  const _Point({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(child: Text(text)),
      ],
    ),
  );
}
