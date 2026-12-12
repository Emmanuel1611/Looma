import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../domain/entities/check_in.dart';
import '../history/history_screen.dart';
import '../history/weekly_summary_screen.dart';
import '../providers.dart';
import '../trips/trip_ui.dart';
import '../widgets/async_view.dart';

/// One-tap messages. Short enough for a notification title.
const quickMessages = [
  '❤️',
  'On my way',
  'Running late',
  'Glad you made it ❤️',
  'Call me when you can',
  'Almost there',
];

Future<void> sendQuickMessage(WidgetRef ref, String text) async {
  await ref
      .read(checkInRepositoryProvider)
      .create(
        spaceId: ref.read(spaceProvider).value!.id,
        uid: ref.read(authUidProvider).value!,
        type: CheckInType.quickMessage,
        message: text,
      );
}

/// Opens turn-by-turn directions to a point in the phone's maps app.
Future<bool> openDirections(double lat, double lng, {String? label}) async {
  final la = lat.toStringAsFixed(6), lo = lng.toStringAsFixed(6);
  final name = Uri.encodeComponent(label ?? 'Partner');
  // geo: lets the person pick any maps app; the web link is the fallback.
  final geo = Uri.parse('geo:$la,$lo?q=$la,$lo($name)');
  try {
    if (await launchUrl(geo)) return true;
  } on Object {
    // No app handles geo: on this device.
  }
  return launchUrl(
    Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$la,$lo'),
    mode: LaunchMode.externalApplication,
  );
}

/// Everything you can do about your partner, in one sheet.
Future<void> showPartnerActions(BuildContext context, WidgetRef ref) async {
  final uid = ref.read(authUidProvider).value;
  final name = ref.read(partnerProvider).value?.displayName ?? 'your partner';
  final loc = ref.read(liveLocationsProvider).value?.where((l) => l.uid != uid).firstOrNull;
  final action = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Send $name a quick message', style: Theme.of(c).textTheme.titleSmall),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final m in quickMessages)
                    ActionChip(label: Text(m), onPressed: () => Navigator.pop(c, 'msg:$m')),
                ],
              ),
            ),
            const Divider(height: 24),
            ListTile(
              leading: const Icon(Icons.navigation_outlined),
              title: Text('Directions to $name'),
              subtitle: Text(loc == null ? 'No location shared yet' : 'Opens your maps app'),
              enabled: loc != null,
              onTap: () => Navigator.pop(c, 'directions'),
            ),
            ListTile(
              leading: const Icon(Icons.notifications_active_outlined),
              title: Text('Ask $name to check in'),
              onTap: () => Navigator.pop(c, 'ask'),
            ),
            ListTile(
              leading: const Icon(Icons.directions),
              title: const Text('Share a trip'),
              subtitle: Text('$name sees when you\'ll arrive'),
              onTap: () => Navigator.pop(c, 'trip'),
            ),
            ListTile(
              leading: const Icon(Icons.history),
              title: const Text('Location history'),
              onTap: () => Navigator.pop(c, 'history'),
            ),
            ListTile(
              leading: const Icon(Icons.insights),
              title: const Text('Weekly summary'),
              subtitle: const Text('Distance, time at places and driving'),
              onTap: () => Navigator.pop(c, 'week'),
            ),
          ],
        ),
      ),
    ),
  );
  if (action == null || !context.mounted) return;
  try {
    switch (action) {
      case final String m when m.startsWith('msg:'):
        await sendQuickMessage(ref, m.substring(4));
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Sent to $name')));
        }
      case 'directions':
        if (loc != null && !await openDirections(loc.lat, loc.lng, label: name)) {
          if (context.mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('No maps app found')));
          }
        }
      case 'ask':
        await ref
            .read(checkInRepositoryProvider)
            .create(
              spaceId: ref.read(spaceProvider).value!.id,
              uid: uid!,
              type: CheckInType.request,
            );
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('Asked $name to check in')));
        }
      case 'trip':
        await startTripFlow(context, ref);
      case 'week':
        await Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => const WeeklySummaryScreen()));
      case 'history':
        await Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => const HistoryScreen()));
    }
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}
