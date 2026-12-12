import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/geo.dart';
import '../../domain/entities/check_in.dart';
import '../../domain/logic/power_profile.dart';
import '../../services/notification_service.dart';
import '../partner/partner_actions.dart';
import '../providers.dart';
import '../widgets/async_view.dart';

/// Accountability feed: manual check-ins, automatic arrivals/departures and
/// "please check in" requests, with partner acknowledgement.
class CheckInsScreen extends ConsumerWidget {
  const CheckInsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = ref.watch(authUidProvider).value;
    final me = ref.watch(currentUserProvider).value;
    final partner = ref.watch(partnerProvider).value;
    final items = ref.watch(checkInsProvider).value ?? const [];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _checkIn(context, ref),
                  icon: const Icon(Icons.check_circle),
                  label: const Text('Check in'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _requestCheckIn(context, ref),
                  icon: const Icon(Icons.notifications_active_outlined),
                  label: Text('Ask ${partner?.displayName ?? 'partner'}'),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: items.isEmpty
              ? const Center(child: Text('No check-ins yet.'))
              : ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final c = items[i];
                    final mine = c.uid == uid;
                    final name = mine ? 'You' : (partner?.displayName ?? 'Partner');
                    final (title, body) = NotificationService.describe(c, partnerName: name);
                    final sos = c.type == CheckInType.sos;
                    return ListTile(
                      tileColor: sos ? const Color(0xFFD32F2F).withValues(alpha: 0.10) : null,
                      iconColor: sos ? const Color(0xFFD32F2F) : null,
                      leading: Avatar.of(
                        mine ? me : partner,
                        fallbackName: mine ? 'Me' : '?',
                        color: mine ? Theme.of(context).colorScheme.secondary : null,
                      ),
                      title: Text(title),
                      subtitle: Text(
                        '$body\n${timeAgo(c.createdAt)}'
                        '${c.isAcknowledged ? (sos ? (mine ? ' · they\'re on it ✓' : ' · you saw it ✓') : ' · seen ✓') : ''}'
                        '${sos && !mine && !c.isAcknowledged ? '\nTap to let them know you saw it' : ''}',
                      ),
                      isThreeLine: true,
                      trailing: (!mine && _heartable.contains(c.type))
                          ? IconButton(
                              tooltip: 'Send "Glad you made it ❤️"',
                              icon: const Icon(Icons.favorite_border, color: Colors.pink),
                              onPressed: () async {
                                await sendQuickMessage(ref, 'Glad you made it ❤️');
                                if (!c.isAcknowledged) {
                                  await ref
                                      .read(checkInRepositoryProvider)
                                      .acknowledge(
                                        spaceId: ref.read(spaceProvider).value!.id,
                                        checkInId: c.id,
                                        uid: uid!,
                                      );
                                }
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context)
                                      .showSnackBar(const SnackBar(content: Text('Sent ❤️')));
                                }
                              },
                            )
                          : Icon(_icon(c.type)),
                      onTap: (!mine && !c.isAcknowledged)
                          ? () => ref
                                .read(checkInRepositoryProvider)
                                .acknowledge(
                                  spaceId: ref.read(spaceProvider).value!.id,
                                  checkInId: c.id,
                                  uid: uid!,
                                )
                          : null,
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// Partner check-ins you can answer with a heart, Life360 style.
  static const _heartable = {CheckInType.arrival, CheckInType.tripArrived};

  static IconData _icon(CheckInType t) => switch (t) {
    CheckInType.manual => Icons.check_circle_outline,
    CheckInType.arrival => Icons.login,
    CheckInType.departure => Icons.logout,
    CheckInType.request => Icons.help_outline,
    CheckInType.sos => Icons.sos,
    CheckInType.lowBattery => Icons.battery_alert,
    CheckInType.sharingStopped => Icons.location_off,
    CheckInType.locationOff => Icons.gps_off,
    CheckInType.tripStarted => Icons.directions,
    CheckInType.tripArrived => Icons.flag,
    CheckInType.sharingPaused => Icons.pause_circle_outline,
    CheckInType.sharingResumed => Icons.play_circle_outline,
    CheckInType.quickMessage => Icons.chat_bubble_outline,
  };

  Future<void> _checkIn(BuildContext context, WidgetRef ref) async {
    final message = await _prompt(
      context,
      title: 'Check in',
      hint: 'Optional note, e.g. "Leaving work"',
    );
    if (message == null) return;
    final uid = ref.read(authUidProvider).value!;
    final spaceId = ref.read(spaceProvider).value!.id;
    try {
      // One fresh, precise fix for the check-in itself.
      final pos = await ref.read(positionSourceProvider).current(PowerProfile.high);
      final battery = await ref.read(batterySourceProvider).level();
      final places = ref.read(placesProvider).value ?? const [];
      final here = pos == null
          ? null
          : places
                .where((p) => distanceInMeters(pos.lat, pos.lng, p.lat, p.lng) <= p.radiusMeters)
                .firstOrNull;
      await ref
          .read(checkInRepositoryProvider)
          .create(
            spaceId: spaceId,
            uid: uid,
            type: CheckInType.manual,
            message: message,
            placeId: here?.id,
            placeName: here?.name,
            lat: pos?.lat,
            lng: pos?.lng,
            batteryLevel: battery,
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Checked in')));
      }
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _requestCheckIn(BuildContext context, WidgetRef ref) async {
    final message = await _prompt(context, title: 'Ask for a check-in', hint: 'Optional message');
    if (message == null) return;
    try {
      await ref
          .read(checkInRepositoryProvider)
          .create(
            spaceId: ref.read(spaceProvider).value!.id,
            uid: ref.read(authUidProvider).value!,
            type: CheckInType.request,
            message: message,
          );
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  /// Returns the entered text ('' allowed) or null when cancelled.
  Future<String?> _prompt(BuildContext context, {required String title, required String hint}) {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          maxLength: 280,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('Send')),
        ],
      ),
    );
  }
}
