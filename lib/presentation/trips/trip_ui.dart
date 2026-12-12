import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/geo.dart';
import '../../domain/entities/check_in.dart';
import '../../domain/entities/trip.dart';
import '../../domain/logic/power_profile.dart';
import '../../domain/logic/trip_progress.dart';
import '../home/sharing_controller.dart';
import '../providers.dart';
import '../widgets/async_view.dart';

/// A place you can head to.
class _Destination {
  const _Destination({
    required this.name,
    required this.lat,
    required this.lng,
    required this.radius,
    required this.icon,
    this.placeId,
  });
  final String name;
  final double lat;
  final double lng;
  final double radius;
  final IconData icon;
  final String? placeId;
}

/// "Share a trip": pick a destination, then your partner sees a live ETA
/// and gets told when you arrive.
Future<void> startTripFlow(BuildContext context, WidgetRef ref) async {
  final uid = ref.read(authUidProvider).value;
  final space = ref.read(spaceProvider).value;
  if (uid == null || space == null || !space.isActive) return;
  final partner = ref.read(partnerProvider).value;
  final partnerLoc = ref.read(liveLocationsProvider).value?.where((l) => l.uid != uid).firstOrNull;
  final places = ref.read(placesProvider).value ?? const [];

  final options = [
    for (final p in places)
      _Destination(
        name: p.name,
        lat: p.lat,
        lng: p.lng,
        radius: p.radiusMeters,
        icon: Icons.place,
        placeId: p.id,
      ),
    if (partnerLoc != null)
      _Destination(
        name: partner?.displayName ?? 'Partner',
        lat: partnerLoc.lat,
        lng: partnerLoc.lng,
        radius: 150,
        icon: Icons.favorite,
      ),
  ];

  final picked = await showModalBottomSheet<_Destination>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const ListTile(
            title: Text('Where are you heading?'),
            subtitle: Text('Your partner sees when you\'ll get there and is told when you arrive.'),
          ),
          if (options.isEmpty)
            const ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('Save a place first'),
              subtitle: Text('Long-press the map to add Home, Work and so on.'),
            ),
          for (final o in options)
            ListTile(
              leading: Icon(o.icon),
              title: Text(o.placeId == null ? 'To ${o.name} (where they are now)' : o.name),
              onTap: () => Navigator.pop(c, o),
            ),
        ],
      ),
    ),
  );
  if (picked == null || !context.mounted) return;

  try {
    final fix = await ref
        .read(positionSourceProvider)
        .current(PowerProfile.high)
        .timeout(const Duration(seconds: 10), onTimeout: () => null)
        .catchError((Object _) => null);
    final mine = ref.read(liveLocationsProvider).value?.where((l) => l.uid == uid).firstOrNull;
    final lat = fix?.lat ?? mine?.lat;
    final lng = fix?.lng ?? mine?.lng;

    final estimator = EtaEstimator();
    double? remaining;
    DateTime? eta;
    if (lat != null && lng != null) {
      remaining = distanceInMeters(lat, lng, picked.lat, picked.lng) * estimator.roadFactor;
      eta = DateTime.now().add(estimator.timeFor(remaining));
    }

    await ref
        .read(tripRepositoryProvider)
        .start(
          spaceId: space.id,
          uid: uid,
          destName: picked.name,
          destLat: picked.lat,
          destLng: picked.lng,
          arriveRadius: picked.radius.clamp(50, 5000).toDouble(),
          destPlaceId: picked.placeId,
          etaAt: eta,
          remainingMeters: remaining,
        );
    await ref
        .read(checkInRepositoryProvider)
        .create(
          spaceId: space.id,
          uid: uid,
          type: CheckInType.tripStarted,
          message: eta == null
              ? null
              : 'About ${formatDuration(eta.difference(DateTime.now()))}'
                    ' · ${formatDistance(remaining!)}',
          placeId: picked.placeId,
          placeName: picked.placeId == null ? null : picked.name,
          lat: lat,
          lng: lng,
          batteryLevel: await ref.read(batterySourceProvider).level(),
        );

    if (!context.mounted) return;
    final sharing = ref.read(sharingControllerProvider).value?.running ?? false;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          sharing
              ? 'Trip shared. Your ETA updates as you move.'
              : 'Trip shared, but sharing is off, so your ETA won\'t update. Turn sharing on.',
        ),
      ),
    );
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

String formatDuration(Duration d) {
  final m = d.inMinutes.clamp(1, 100000);
  if (m < 60) return '$m min';
  final rest = m % 60;
  return '${m ~/ 60} h${rest == 0 ? '' : ' $rest min'}';
}

String formatDistance(double m) =>
    m < 1000 ? '${(m / 10).round() * 10} m' : '${(m / 1000).toStringAsFixed(1)} km';

/// Banners for active trips, shown at the top of the map.
class TripBanners extends ConsumerWidget {
  const TripBanners({super.key, this.now});

  /// For previews and tests.
  final DateTime? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = ref.watch(authUidProvider).value;
    final trips = (ref.watch(tripsProvider).value ?? const <Trip>[])
        .where((t) => t.isActive)
        .toList();
    if (trips.isEmpty) return const SizedBox.shrink();
    final partnerName = ref.watch(partnerProvider).value?.displayName ?? 'Your partner';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final t in trips)
          _TripCard(
            trip: t,
            mine: t.uid == uid,
            partnerName: partnerName,
            now: now ?? DateTime.now(),
            onCancel: t.uid == uid
                ? () => ref
                      .read(tripRepositoryProvider)
                      .finish(
                        spaceId: ref.read(spaceProvider).value!.id,
                        uid: uid!,
                        status: TripStatus.cancelled,
                      )
                : null,
          ),
      ],
    );
  }
}

class _TripCard extends StatelessWidget {
  const _TripCard({
    required this.trip,
    required this.mine,
    required this.partnerName,
    required this.now,
    this.onCancel,
  });

  final Trip trip;
  final bool mine;
  final String partnerName;
  final DateTime now;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final eta = trip.etaAt;
    final time = MaterialLocalizations.of(context);
    final late = eta != null && now.isAfter(eta.add(const Duration(minutes: 5)));
    final who = mine ? 'You are' : '$partnerName is';
    final parts = <String>[
      if (eta != null && !late)
        'Arriving ${time.formatTimeOfDay(TimeOfDay.fromDateTime(eta))}'
            ' (in ${formatDuration(eta.difference(now))})',
      if (late) 'Running late (expected ${time.formatTimeOfDay(TimeOfDay.fromDateTime(eta))})',
      if (trip.remainingMeters != null) '${formatDistance(trip.remainingMeters!)} to go',
    ];
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 3,
      child: ListTile(
        leading: Icon(Icons.directions, color: late ? scheme.error : scheme.primary, size: 30),
        title: Text('$who heading to ${trip.destName}'),
        subtitle: Text(
          parts.isEmpty ? 'Working out the arrival time…' : parts.join(' · '),
          style: late ? TextStyle(color: scheme.error, fontWeight: FontWeight.w600) : null,
        ),
        trailing: onCancel == null
            ? null
            : TextButton(onPressed: onCancel, child: const Text('End')),
      ),
    );
  }
}
