import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/geo.dart';
import '../../services/muted_places_store.dart';
import '../providers.dart';

final mutedPlacesStoreProvider = Provider((_) => MutedPlacesStore());

/// Places whose arrival/leave notifications this phone hides.
final mutedPlacesProvider = FutureProvider<Set<String>>(
  (ref) => ref.watch(mutedPlacesStoreProvider).load(),
);

class PlacesScreen extends ConsumerWidget {
  const PlacesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final places = ref.watch(placesProvider).value ?? const [];
    final uid = ref.watch(authUidProvider).value;
    final live = ref.watch(liveLocationsProvider).value ?? const [];
    final me = live.where((l) => l.uid == uid).firstOrNull;
    final muted = ref.watch(mutedPlacesProvider).value ?? const <String>{};

    if (places.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(
            'No saved places yet.\n\nLong-press anywhere on the map to add '
            'Home, Work or the Gym. You\'ll both be notified on arrival.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return ListView.separated(
      itemCount: places.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final p = places[i];
        final distance = me == null ? null : distanceInMeters(me.lat, me.lng, p.lat, p.lng);
        final inside = distance != null && distance <= p.radiusMeters;
        return ListTile(
          leading: CircleAvatar(child: Icon(inside ? Icons.where_to_vote : Icons.place)),
          title: Text(p.name),
          subtitle: Text(
            '${p.radiusMeters.round()} m radius'
            '${distance == null ? '' : ' · ${_fmt(distance)} away'}'
            '${inside ? ' · you are here' : ''}',
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: muted.contains(p.id)
                    ? 'Notify me about ${p.name} again'
                    : 'Stop notifying me about ${p.name}',
                icon: Icon(
                  muted.contains(p.id)
                      ? Icons.notifications_off_outlined
                      : Icons.notifications_active_outlined,
                ),
                onPressed: () async {
                  final nowMuted = !muted.contains(p.id);
                  await ref.read(mutedPlacesStoreProvider).setMuted(p.id, nowMuted);
                  ref.invalidate(mutedPlacesProvider);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          nowMuted
                              ? 'No more arrive/leave notifications for ${p.name} on this phone. '
                                    'They still show in Check-ins.'
                              : 'You\'ll be notified about ${p.name} again',
                        ),
                      ),
                    );
                  }
                },
              ),
              IconButton(
                tooltip: 'Delete',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => ref
                    .read(placeRepositoryProvider)
                    .deletePlace(spaceId: ref.read(spaceProvider).value!.id, placeId: p.id),
              ),
            ],
          ),
        );
      },
    );
  }

  static String _fmt(double m) =>
      m < 1000 ? '${m.round()} m' : '${(m / 1000).toStringAsFixed(1)} km';
}
