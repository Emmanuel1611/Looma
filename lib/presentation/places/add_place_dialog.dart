import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/entities/saved_place.dart';
import '../providers.dart';
import '../widgets/async_view.dart';

/// Saves a geofence at [lat]/[lng]. Opened by long-pressing the map.
Future<void> showAddPlaceDialog(
  BuildContext context,
  WidgetRef ref, {
  required double lat,
  required double lng,
}) async {
  final name = TextEditingController();
  var radius = 150.0;
  final saved = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: const Text('Save this place'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: name,
              autofocus: true,
              maxLength: 60,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name', hintText: 'Home, Work, Gym…'),
            ),
            Text('Arrival radius: ${radius.round()} m'),
            Slider(
              value: radius,
              min: SavedPlace.minRadius,
              max: 1000,
              divisions: 19,
              label: '${radius.round()} m',
              onChanged: (v) => setState(() => radius = v),
            ),
            const Text(
              'You both get an alert when either of you arrives or leaves.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (name.text.trim().isNotEmpty) Navigator.pop(c, true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
  if (saved != true) return;
  final uid = ref.read(authUidProvider).value!;
  final space = ref.read(spaceProvider).value!;
  try {
    await ref
        .read(placeRepositoryProvider)
        .addPlace(
          spaceId: space.id,
          uid: uid,
          name: name.text,
          lat: lat,
          lng: lng,
          radiusMeters: radius,
        );
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}
