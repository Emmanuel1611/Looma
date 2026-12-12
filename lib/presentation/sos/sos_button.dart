import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../domain/entities/check_in.dart';
import '../../domain/logic/power_profile.dart';
import '../../services/emergency_contact_store.dart';
import '../../services/notification_service.dart';
import '../providers.dart';
import '../widgets/async_view.dart';

final emergencyContactStoreProvider = Provider((_) => EmergencyContactStore());

/// Red SOS pill for the app bar. Hold it for [holdDuration] to alert the
/// partner; a tap only explains how it works, so it can't fire by accident.
class SosButton extends ConsumerStatefulWidget {
  const SosButton({super.key, this.holdDuration = const Duration(seconds: 2)});

  final Duration holdDuration;

  @override
  ConsumerState<SosButton> createState() => _SosButtonState();
}

class _SosButtonState extends ConsumerState<SosButton> with SingleTickerProviderStateMixin {
  late final AnimationController _hold = AnimationController(
    vsync: this,
    duration: widget.holdDuration,
  )..addStatusListener(_onHoldStatus);
  bool _sending = false;

  @override
  void dispose() {
    _hold.dispose();
    super.dispose();
  }

  void _onHoldStatus(AnimationStatus s) {
    if (s == AnimationStatus.completed) {
      _hold.reset();
      unawaited(_send());
    }
  }

  Future<void> _send() async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      final sent = await sendSos(ref);
      if (mounted) await showSosSentSheet(context, ref, sent);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const red = Color(0xFFD32F2F);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Semantics(
        button: true,
        label: 'SOS. Hold for two seconds to alert your partner.',
        child: GestureDetector(
          onTap: () => ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Hold SOS for 2 seconds to alert your partner.')),
          ),
          onLongPressDown: (_) => _sending ? null : _hold.forward(),
          onLongPressUp: () => _hold.status == AnimationStatus.completed ? null : _hold.reverse(),
          onLongPressCancel: () => _hold.reverse(),
          child: AnimatedBuilder(
            animation: _hold,
            builder: (context, _) => Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 44,
                  height: 44,
                  child: CircularProgressIndicator(
                    value: _sending ? null : _hold.value,
                    strokeWidth: 3,
                    color: red,
                    backgroundColor: red.withValues(alpha: 0.15),
                  ),
                ),
                const CircleAvatar(
                  radius: 17,
                  backgroundColor: red,
                  child: Text(
                    'SOS',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What was sent, so the follow-up sheet can share the same position.
class SentSos {
  const SentSos({this.lat, this.lng, this.batteryLevel});
  final double? lat;
  final double? lng;
  final int? batteryLevel;
}

/// Posts the SOS check-in with the best position available right now.
Future<SentSos> sendSos(WidgetRef ref) async {
  final uid = ref.read(authUidProvider).value!;
  final space = ref.read(spaceProvider).value;
  if (space == null || !space.isActive) {
    throw StateError('Pair with your partner first so they can get your SOS.');
  }
  // A fresh fix if we can get one quickly, else the last shared position.
  final fix = await ref
      .read(positionSourceProvider)
      .current(PowerProfile.high)
      .timeout(const Duration(seconds: 10), onTimeout: () => null)
      .catchError((Object _) => null);
  final mine = ref.read(liveLocationsProvider).value?.where((l) => l.uid == uid).firstOrNull;
  final lat = fix?.lat ?? mine?.lat;
  final lng = fix?.lng ?? mine?.lng;
  final battery = await ref.read(batterySourceProvider).level();
  await ref
      .read(checkInRepositoryProvider)
      .create(
        spaceId: space.id,
        uid: uid,
        type: CheckInType.sos,
        message: 'SOS: I need help',
        lat: lat,
        lng: lng,
        batteryLevel: battery,
      );
  return SentSos(lat: lat, lng: lng, batteryLevel: battery);
}

String sosSmsText(SentSos s, {required String myName}) {
  final link = NotificationService.mapLink(s.lat, s.lng);
  final where = link == null ? 'I could not get my location.' : 'My location: $link';
  final battery = s.batteryLevel == null ? '' : ' Battery ${s.batteryLevel}%.';
  return 'SOS from $myName: I need help. $where$battery';
}

Future<void> showSosSentSheet(BuildContext context, WidgetRef ref, SentSos sent) async {
  final partner = ref.read(partnerProvider).value?.displayName ?? 'Your partner';
  final myName = ref.read(currentUserProvider).value?.displayName ?? 'Looma user';
  final contact = await ref.read(emergencyContactStoreProvider).load();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.sos, color: Color(0xFFD32F2F), size: 36),
            title: Text('SOS sent to $partner'),
            subtitle: const Text(
              'They get a loud alert if Looma is running on their phone. '
              'Text or call someone too if you can.',
            ),
          ),
          const Divider(),
          if (contact != null) ...[
            ListTile(
              leading: const Icon(Icons.sms),
              title: Text('Text ${contact.name}'),
              subtitle: const Text('Opens your SMS app with your location filled in'),
              onTap: () => launchUrl(
                Uri.parse(
                  'sms:${contact.phone}?body='
                  '${Uri.encodeComponent(sosSmsText(sent, myName: myName))}',
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.call),
              title: Text('Call ${contact.name}'),
              onTap: () => launchUrl(Uri(scheme: 'tel', path: contact.phone)),
            ),
          ] else
            ListTile(
              leading: const Icon(Icons.person_add_alt),
              title: const Text('Add an emergency contact'),
              subtitle: const Text('So next time you can text them your location in one tap'),
              onTap: () async {
                Navigator.pop(c);
                await editEmergencyContact(context, ref);
              },
            ),
          ListTile(
            leading: const Icon(Icons.local_police_outlined),
            title: const Text('Call emergency services (112)'),
            subtitle: const Text('112 works on mobile networks in most countries'),
            onTap: () => launchUrl(Uri(scheme: 'tel', path: '112')),
          ),
          ListTile(
            leading: const Icon(Icons.check_circle_outline),
            title: const Text("I'm safe now"),
            subtitle: Text('Tells $partner the emergency is over'),
            onTap: () async {
              Navigator.pop(c);
              await _imSafe(context, ref);
            },
          ),
        ],
      ),
    ),
  );
}

Future<void> _imSafe(BuildContext context, WidgetRef ref) async {
  try {
    await ref
        .read(checkInRepositoryProvider)
        .create(
          spaceId: ref.read(spaceProvider).value!.id,
          uid: ref.read(authUidProvider).value!,
          type: CheckInType.manual,
          message: "I'm safe now",
          batteryLevel: await ref.read(batterySourceProvider).level(),
        );
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

/// Dialog to set or clear the emergency contact.
Future<void> editEmergencyContact(BuildContext context, WidgetRef ref) async {
  final store = ref.read(emergencyContactStoreProvider);
  final current = await store.load();
  if (!context.mounted) return;
  final name = TextEditingController(text: current?.name);
  final phone = TextEditingController(text: current?.phone);
  final result = await showDialog<EmergencyContact?>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Emergency contact'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'After an SOS, Looma offers to text this person your location. '
            'It stays on this phone.',
          ),
          TextField(
            controller: name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          TextField(
            controller: phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Phone number'),
          ),
        ],
      ),
      actions: [
        if (current != null)
          TextButton(
            onPressed: () => Navigator.pop(c, const EmergencyContact(name: '', phone: '')),
            child: const Text('Remove'),
          ),
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            final p = phone.text.trim();
            if (p.isEmpty) return;
            final n = name.text.trim();
            Navigator.pop(c, EmergencyContact(name: n.isEmpty ? p : n, phone: p));
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );
  if (result == null) return;
  await store.save(result.phone.isEmpty ? null : result);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.phone.isEmpty ? 'Emergency contact removed' : 'Emergency contact saved',
        ),
      ),
    );
  }
}
