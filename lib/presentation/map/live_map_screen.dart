import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/geo.dart';
import '../../domain/entities/app_user.dart';
import '../../domain/entities/location_sample.dart';
import '../home/pause_sheet.dart';
import '../home/sharing_controller.dart';
import '../onboarding/permissions_screen.dart';
import '../places/add_place_dialog.dart';
import '../providers.dart';
import '../partner/partner_actions.dart';
import '../trips/trip_ui.dart';
import '../widgets/async_view.dart';

/// Live map of both partners plus the couple's geofences.
///
/// Reads only `spaces/{id}/liveLocations` (one small doc per member), so the
/// map costs two document reads per update rather than scanning history.
class LiveMapScreen extends ConsumerStatefulWidget {
  const LiveMapScreen({super.key});

  @override
  ConsumerState<LiveMapScreen> createState() => _LiveMapScreenState();
}

class _LiveMapScreenState extends ConsumerState<LiveMapScreen> {
  final _map = MapController();
  bool _centeredOnce = false;
  bool _mapReady = false;
  VoidCallback? _pendingMove;

  void _focus(LiveLocation? l) {
    if (l == null) return;
    _map.move(LatLng(l.lat, l.lng), 16);
  }

  /// First view frames both partners, leaving room for the bottom card.
  void _fitBoth(LiveLocation? a, LiveLocation? b) {
    if (a == null || b == null) {
      _focus(a ?? b);
      return;
    }
    _map.fitCamera(
      CameraFit.coordinates(
        coordinates: [LatLng(a.lat, a.lng), LatLng(b.lat, b.lng)],
        padding: const EdgeInsets.fromLTRB(90, 140, 90, 260),
        maxZoom: 17,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final uid = ref.watch(authUidProvider).value;
    final me = ref.watch(currentUserProvider).value;
    final partner = ref.watch(partnerProvider).value;
    final live = ref.watch(liveLocationsProvider).value ?? const [];
    final places = ref.watch(placesProvider).value ?? const [];
    final sharing = ref.watch(sharingControllerProvider).value;
    final status = ref.watch(trackerStatusProvider).value;
    final scheme = Theme.of(context).colorScheme;

    final myLoc = live.where((l) => l.uid == uid).firstOrNull;
    final partnerLoc = live.where((l) => l.uid != uid).firstOrNull;
    final partnerPause = ref
        .watch(pausesProvider)
        .value
        ?.where((p) => p.uid != uid && p.isActiveAt(DateTime.now()))
        .firstOrNull;

    if (!_centeredOnce && (partnerLoc ?? myLoc) != null) {
      _centeredOnce = true;
      void move() => _fitBoth(myLoc, partnerLoc);
      // The controller can only move once the map has a size.
      if (_mapReady) {
        WidgetsBinding.instance.addPostFrameCallback((_) => move());
      } else {
        _pendingMove = move;
      }
    }

    final start = partnerLoc ?? myLoc;

    return Stack(
      children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            initialCenter: start == null ? const LatLng(0, 0) : LatLng(start.lat, start.lng),
            initialZoom: start == null ? 2 : 16,
            onMapReady: () {
              _mapReady = true;
              final move = _pendingMove;
              _pendingMove = null;
              // Wait a frame so the camera knows the map's real size.
              if (move != null) WidgetsBinding.instance.addPostFrameCallback((_) => move());
            },
            onLongPress: (_, p) =>
                showAddPlaceDialog(context, ref, lat: p.latitude, lng: p.longitude),
          ),
          children: [
            ref.watch(mapBaseLayerProvider),
            CircleLayer(
              circles: [
                for (final p in places)
                  CircleMarker(
                    point: LatLng(p.lat, p.lng),
                    radius: p.radiusMeters,
                    useRadiusInMeter: true,
                    color: scheme.tertiary.withValues(alpha: 0.15),
                    borderColor: scheme.tertiary,
                    borderStrokeWidth: 2,
                  ),
                for (final l in [myLoc, partnerLoc].nonNulls)
                  if ((l.accuracy ?? 0) > 20)
                    CircleMarker(
                      point: LatLng(l.lat, l.lng),
                      radius: l.accuracy!,
                      useRadiusInMeter: true,
                      color: scheme.primary.withValues(alpha: 0.08),
                    ),
              ],
            ),
            MarkerLayer(
              markers: [
                for (final p in places)
                  // Label floats above the fence centre so avatars don't hide it.
                  Marker(
                    point: LatLng(p.lat, p.lng),
                    width: 140,
                    height: 96,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: scheme.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: scheme.tertiary),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.place, size: 14, color: scheme.tertiary),
                            const SizedBox(width: 2),
                            Text(
                              p.name,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: scheme.tertiary,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (myLoc != null)
                  Marker(
                    point: LatLng(myLoc.lat, myLoc.lng),
                    width: 44,
                    height: 44,
                    child: Avatar.of(me, fallbackName: 'Me', color: scheme.secondary),
                  ),
                if (partnerLoc != null)
                  Marker(
                    point: LatLng(partnerLoc.lat, partnerLoc.lng),
                    width: 52,
                    height: 52,
                    child: Avatar.of(partner, radius: 22),
                  ),
              ],
            ),
            // OSM's tile policy requires visible attribution. Top-right keeps
            // it clear of the partner card.
            SimpleAttributionLayer.singleLink(
              text: '© OpenStreetMap contributors',
              alignment: Alignment.topRight,
            ),
          ],
        ),
        Positioned(
          top: 12,
          left: 12,
          right: 12,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (sharing != null && !sharing.running)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.location_off),
                    title: const Text('You are not sharing your location'),
                    subtitle: const Text('Your partner can\'t see you or get arrival alerts.'),
                    trailing: FilledButton(
                      onPressed: () => Navigator.of(context)
                          .push(MaterialPageRoute<void>(builder: (_) => const PermissionsScreen())),
                      child: const Text('Start'),
                    ),
                  ),
                ),
              const MyPauseBanner(),
              const TripBanners(),
            ],
          ),
        ),
        Positioned(
          left: 12,
          right: 12,
          bottom: 12,
          child: _PartnerCard(
            name: partner?.displayName ?? 'Your partner',
            profile: partner,
            partner: partnerLoc,
            me: myLoc,
            statusText: status?.active == true ? status!.describe() : null,
            pauseText: partnerPause == null
                ? null
                : 'Paused sharing ${pauseUntilText(context, partnerPause)}',
            onFocusPartner: () => _focus(partnerLoc),
            onFocusMe: () => _focus(myLoc),
            onDirections: () => partnerLoc == null
                ? null
                : openDirections(partnerLoc.lat, partnerLoc.lng, label: partner?.displayName),
            onMore: () => showPartnerActions(context, ref),
          ),
        ),
      ],
    );
  }
}

class _PartnerCard extends StatelessWidget {
  const _PartnerCard({
    required this.name,
    required this.profile,
    required this.partner,
    required this.me,
    required this.statusText,
    required this.onFocusPartner,
    required this.onFocusMe,
    required this.onMore,
    required this.onDirections,
    this.pauseText,
  });

  final String name;
  final AppUser? profile;
  final LiveLocation? partner;
  final LiveLocation? me;
  final String? statusText;
  final VoidCallback onFocusPartner;
  final VoidCallback onFocusMe;
  final VoidCallback onMore;
  final VoidCallback onDirections;
  final String? pauseText;

  @override
  Widget build(BuildContext context) {
    final p = partner;
    final m = me;
    final distance = (p != null && m != null) ? distanceInMeters(p.lat, p.lng, m.lat, m.lng) : null;
    final theme = Theme.of(context);
    return Card(
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
        child: Row(
          children: [
            Avatar.of(profile, fallbackName: name, radius: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(name, style: theme.textTheme.titleMedium),
                  Text(
                    p == null
                        ? 'No location shared yet'
                        : 'Updated ${timeAgo(p.updatedAt)}'
                              '${distance == null ? '' : ' · ${_fmt(distance)} from you'}',
                    style: theme.textTheme.bodySmall,
                  ),
                  if (p?.batteryLevel != null)
                    Row(
                      children: [
                        Icon(
                          p!.isCharging
                              ? Icons.battery_charging_full
                              : _batteryIcon(p.batteryLevel!),
                          size: 16,
                          color: p.batteryLevel! < 20 && !p.isCharging
                              ? theme.colorScheme.error
                              : null,
                        ),
                        Text(' ${p.batteryLevel}%', style: theme.textTheme.bodySmall),
                      ],
                    ),
                  if (pauseText != null)
                    Row(
                      children: [
                        Icon(
                          Icons.pause_circle_outline,
                          size: 16,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            pauseText!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  if (statusText != null)
                    Text('You: $statusText', style: theme.textTheme.labelSmall),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Directions to $name',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.navigation_outlined),
              onPressed: p == null ? null : onDirections,
            ),
            IconButton(
              tooltip: 'More: message, check in, trip, history',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.more_horiz),
              onPressed: onMore,
            ),
            IconButton(
              tooltip: 'Me',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.my_location),
              onPressed: onFocusMe,
            ),
            IconButton.filledTonal(
              tooltip: 'Find $name',
              icon: const Icon(Icons.person_pin_circle),
              onPressed: onFocusPartner,
            ),
          ],
        ),
      ),
    );
  }

  static IconData _batteryIcon(int level) => switch (level) {
    >= 90 => Icons.battery_full,
    >= 60 => Icons.battery_5_bar,
    >= 40 => Icons.battery_4_bar,
    >= 20 => Icons.battery_2_bar,
    _ => Icons.battery_alert,
  };

  static String _fmt(double m) =>
      m < 1000 ? '${m.round()} m' : '${(m / 1000).toStringAsFixed(1)} km';
}
