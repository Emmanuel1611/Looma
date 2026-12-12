import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/geo.dart';
import '../providers.dart';

class PlacesScreen extends ConsumerWidget {
  const PlacesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final places = ref.watch(placesProvider).value ?? const [];
    final uid = ref.watch(authUidProvider).value;
    final live = ref.watch(liveLocationsProvider).value ?? const [];
    final me = live.where((l) => l.uid == uid).firstOrNull;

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
          trailing: IconButton(
            tooltip: 'Delete',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => ref
                .read(placeRepositoryProvider)
                .deletePlace(spaceId: ref.read(spaceProvider).value!.id, placeId: p.id),
          ),
        );
      },
    );
  }

  static String _fmt(double m) =>
      m < 1000 ? '${m.round()} m' : '${(m / 1000).toStringAsFixed(1)} km';
}
