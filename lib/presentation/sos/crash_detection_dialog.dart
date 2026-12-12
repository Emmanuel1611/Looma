import 'package:material_ui/material_ui.dart';

import '../../services/crash_settings.dart';

/// ⋮ → Crash detection: explains what it does, then turns it on or off.
Future<void> editCrashDetection(BuildContext context, {CrashSettings? settings}) async {
  final store = settings ?? CrashSettings();
  var on = await store.isEnabled();
  if (!context.mounted) return;
  final result = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        icon: const Icon(Icons.car_crash_outlined),
        title: const Text('Crash detection'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'While you drive, Looma watches for a hard jolt followed by the car '
              'stopping. Your phone then rings and shows "Were you in a crash?". '
              'If you don\'t tap "I\'m OK" within 60 seconds, your partner gets an '
              'SOS with your location.',
            ),
            const SizedBox(height: 12),
            const Text(
              'It can miss a crash or, rarely, go off when nothing happened. It '
              'only works while sharing is on and not paused. Don\'t rely on it '
              'instead of calling for help.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Detect crashes while driving'),
              value: on,
              onChanged: (v) => setState(() => on = v),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, on), child: const Text('Save')),
        ],
      ),
    ),
  );
  if (result == null) return;
  await store.setEnabled(result);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(result ? 'Crash detection is on' : 'Crash detection is off')),
    );
  }
}
