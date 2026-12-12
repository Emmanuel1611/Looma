import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/logic/timeline_builder.dart';
import '../providers.dart';

/// How far back the timeline goes. Matches the 30-day history cleanup.
const historyDays = 30;

/// A day of someone's movements: the route on a map, and a list of where
/// they stopped and how they got between stops.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key, this.showPartner = true});

  final bool showPartner;

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  late bool _partner = widget.showPartner;
  late DateTime _day = _dateOnly(DateTime.now());
  Future<DayTimeline>? _future;
  Object? _loadedFor;
  final _map = MapController();
  bool _mapReady = false;

  static DateTime _dateOnly(DateTime t) => DateTime(t.year, t.month, t.day);

  Future<DayTimeline> _load() async {
    final uid = ref.read(authUidProvider).value;
    final space = ref.read(spaceProvider).value;
    final who = _partner ? space?.partnerOf(uid ?? '') : uid;
    if (space == null || who == null) return const DayTimeline(entries: [], points: []);
    final from = _day;
    final to = DateTime(_day.year, _day.month, _day.day + 1);
    final points = await ref
        .read(locationRepositoryProvider)
        .historyBetween(spaceId: space.id, uid: who, from: from, to: to);
    final now = DateTime.now();
    final timeline = const TimelineBuilder().build(
      points,
      until: now.isBefore(to) ? now : to,
      places: ref.read(placesProvider).value ?? const [],
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _fit(timeline));
    return timeline;
  }

  void _fit(DayTimeline t) {
    if (!_mapReady || !mounted || t.isEmpty) return;
    final coords = [for (final p in t.points) LatLng(p.lat, p.lng)];
    if (coords.length == 1) {
      _map.move(coords.single, 15);
      return;
    }
    _map.fitCamera(
      CameraFit.coordinates(coordinates: coords, padding: const EdgeInsets.all(40), maxZoom: 16),
    );
  }

  void _focus(double lat, double lng) {
    if (_mapReady) _map.move(LatLng(lat, lng), 16);
  }

  Future<void> _pickDay() async {
    final today = _dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: today.subtract(const Duration(days: historyDays - 1)),
      lastDate: today,
    );
    if (picked != null) setState(() => _day = _dateOnly(picked));
  }

  void _shiftDay(int days) {
    final today = _dateOnly(DateTime.now());
    final next = DateTime(_day.year, _day.month, _day.day + days);
    final first = today.subtract(const Duration(days: historyDays - 1));
    if (next.isAfter(today) || next.isBefore(first)) return;
    setState(() => _day = next);
  }

  String _dayLabel() {
    final today = _dateOnly(DateTime.now());
    final diff = today.difference(_day).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return MaterialLocalizations.of(context).formatMediumDate(_day);
  }

  @override
  Widget build(BuildContext context) {
    final partnerName = ref.watch(partnerProvider).value?.displayName ?? 'Partner';
    // Reload when the person, the day, or the (async) space and user change.
    final key = (
      _partner,
      _day,
      ref.watch(authUidProvider).value,
      ref.watch(spaceProvider).value?.id,
      ref.watch(placesProvider).value?.length,
    );
    if (_loadedFor != key) {
      _loadedFor = key;
      _future = _load();
    }
    final scheme = Theme.of(context).colorScheme;
    final today = _dateOnly(DateTime.now());

    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                  value: true,
                  label: Text(partnerName),
                  icon: const Icon(Icons.favorite_outline),
                ),
                const ButtonSegment(
                  value: false,
                  label: Text('Me'),
                  icon: Icon(Icons.person_outline),
                ),
              ],
              selected: {_partner},
              onSelectionChanged: (s) => setState(() => _partner = s.first),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: 'Previous day',
                icon: const Icon(Icons.chevron_left),
                onPressed: today.difference(_day).inDays >= historyDays - 1
                    ? null
                    : () => _shiftDay(-1),
              ),
              TextButton.icon(
                onPressed: _pickDay,
                icon: const Icon(Icons.calendar_today, size: 18),
                label: Text(_dayLabel()),
              ),
              IconButton(
                tooltip: 'Next day',
                icon: const Icon(Icons.chevron_right),
                onPressed: _day == today ? null : () => _shiftDay(1),
              ),
            ],
          ),
          Expanded(
            child: FutureBuilder<DayTimeline>(
              future: _future,
              builder: (context, snap) {
                final t = snap.data;
                return Column(
                  children: [
                    SizedBox(
                      height: 260,
                      child: FlutterMap(
                        mapController: _map,
                        options: MapOptions(
                          initialCenter: const LatLng(0, 0),
                          initialZoom: 2,
                          onMapReady: () {
                            _mapReady = true;
                            if (t != null) _fit(t);
                          },
                        ),
                        children: [
                          ref.watch(mapBaseLayerProvider),
                          if (t != null && t.points.length > 1)
                            PolylineLayer(
                              polylines: [
                                Polyline(
                                  points: [for (final p in t.points) LatLng(p.lat, p.lng)],
                                  strokeWidth: 4,
                                  color: scheme.primary,
                                ),
                              ],
                            ),
                          if (t != null)
                            MarkerLayer(
                              markers: [
                                for (final (i, s) in t.stops.indexed)
                                  Marker(
                                    point: LatLng(s.lat, s.lng),
                                    width: 30,
                                    height: 30,
                                    child: CircleAvatar(
                                      backgroundColor: scheme.tertiary,
                                      child: Text(
                                        '${i + 1}',
                                        style: TextStyle(color: scheme.onTertiary, fontSize: 12),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          SimpleAttributionLayer.singleLink(
                            text: '© OpenStreetMap contributors',
                            alignment: Alignment.topRight,
                          ),
                        ],
                      ),
                    ),
                    Expanded(child: _list(context, snap)),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _list(BuildContext context, AsyncSnapshot<DayTimeline> snap) {
    if (snap.connectionState != ConnectionState.done) {
      return const Center(child: CircularProgressIndicator());
    }
    if (snap.hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Could not load history: ${snap.error}', textAlign: TextAlign.center),
        ),
      );
    }
    final t = snap.data!;
    if (t.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'No movement recorded this day.\nLooma only saves points while sharing is on and the phone is moving.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final time = MaterialLocalizations.of(context);
    String hm(DateTime d) => time.formatTimeOfDay(TimeOfDay.fromDateTime(d));
    var stopNo = 0;
    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            '${_km(t.distanceMeters)} travelled · ${t.stops.length} '
            '${t.stops.length == 1 ? 'stop' : 'stops'}',
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        for (final e in t.entries)
          switch (e) {
            TimelineStop() => ListTile(
              leading: CircleAvatar(
                backgroundColor: Theme.of(context).colorScheme.tertiary,
                foregroundColor: Theme.of(context).colorScheme.onTertiary,
                child: Text('${++stopNo}'),
              ),
              title: Text(e.place?.name ?? 'Stop'),
              subtitle: Text('${hm(e.start)} – ${hm(e.end)} · ${_dur(e.duration)}'),
              onTap: () => _focus(e.lat, e.lng),
            ),
            TimelineTrip() => ListTile(
              dense: true,
              leading: const SizedBox(width: 40, child: Icon(Icons.more_vert)),
              title: Text('Moving · ${_km(e.distanceMeters)}'),
              subtitle: Text('${hm(e.start)} – ${hm(e.end)} · ${_dur(e.duration)}'),
              onTap: () => _focus(e.points.last.lat, e.points.last.lng),
            ),
          },
        const SizedBox(height: 24),
      ],
    );
  }

  static String _km(double m) =>
      m < 1000 ? '${m.round()} m' : '${(m / 1000).toStringAsFixed(1)} km';

  static String _dur(Duration d) {
    if (d.inMinutes < 60) return '${d.inMinutes} min';
    final m = d.inMinutes % 60;
    return '${d.inHours} h${m == 0 ? '' : ' $m min'}';
  }
}
