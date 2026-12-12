import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/logic/drive_analyzer.dart';
import '../../domain/logic/timeline_builder.dart';
import '../providers.dart';
import 'weekly_summary_screen.dart';

/// How far back the timeline goes. Matches the 30-day history cleanup.
const historyDays = 30;

/// A day of someone's movements: the route on a map, and a list of where
/// they stopped and how they got between stops.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key, this.showPartner = true, this.initialDay});

  final bool showPartner;

  /// Opens on this day instead of today.
  final DateTime? initialDay;

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  late bool _partner = widget.showPartner;
  late DateTime _day = _dateOnly(widget.initialDay ?? DateTime.now());
  Future<DayTimeline>? _future;
  Object? _loadedFor;
  final _map = MapController();
  bool _mapReady = false;

  /// "Over the limit" threshold for drives, km/h. Kept on this phone.
  int _limitKmh = 80;
  static const _limitKey = 'drive.limitKmh';
  static const limitChoices = [50, 60, 80, 100, 120];

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      final v = p.getInt(_limitKey);
      if (v != null && mounted) setState(() => _limitKmh = v);
    });
  }

  Future<void> _setLimit(int v) async {
    setState(() => _limitKmh = v);
    await (await SharedPreferences.getInstance()).setInt(_limitKey, v);
  }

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
      appBar: AppBar(
        title: const Text('History'),
        actions: [
          IconButton(
            tooltip: 'Weekly summary',
            icon: const Icon(Icons.insights),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => WeeklySummaryScreen(showPartner: _partner)),
            ),
          ),
        ],
      ),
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
    const analyzer = DriveAnalyzer();
    final drives = <TimelineTrip, DriveStats>{
      for (final trip in t.entries.whereType<TimelineTrip>())
        trip: ?analyzer.analyze(trip, speedLimit: fromKmh(_limitKmh.toDouble())),
    };
    final scheme = Theme.of(context).colorScheme;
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
        if (drives.isNotEmpty) _driveSummary(context, drives.values.toList()),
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
            TimelineTrip() when drives[e] != null => ListTile(
              dense: true,
              leading: const SizedBox(width: 40, child: Icon(Icons.directions_car)),
              title: Text(
                'Drive · ${_km(e.distanceMeters)} · top ${kmh(drives[e]!.topSpeed).round()} km/h',
              ),
              subtitle: Text.rich(
                TextSpan(
                  text:
                      '${hm(e.start)} – ${hm(e.end)} · ${_dur(e.duration)}'
                      ' · avg ${kmh(drives[e]!.averageSpeed).round()} km/h',
                  children: [
                    if (drives[e]!.speedingEpisodes > 0)
                      TextSpan(
                        text:
                            '\nOver $_limitKmh km/h for '
                            '${_dur(drives[e]!.timeOverLimit, short: true)}',
                        style: TextStyle(color: scheme.error, fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
              ),
              onTap: () => _focus(e.points.last.lat, e.points.last.lng),
            ),
            TimelineTrip() => ListTile(
              dense: true,
              leading: const SizedBox(width: 40, child: Icon(Icons.directions_walk)),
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

  Widget _driveSummary(BuildContext context, List<DriveStats> drives) {
    final distance = drives.fold<double>(0, (s, d) => s + d.distanceMeters);
    final top = drives.map((d) => d.topSpeed).reduce((a, b) => a > b ? a : b);
    final episodes = drives.fold<int>(0, (s, d) => s + d.speedingEpisodes);
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        child: Row(
          children: [
            Icon(Icons.directions_car, color: scheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${drives.length} ${drives.length == 1 ? 'drive' : 'drives'} · ${_km(distance)}'
                    ' · top ${kmh(top).round()} km/h',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  Text(
                    episodes == 0
                        ? 'Stayed under $_limitKmh km/h'
                        : 'Went over $_limitKmh km/h $episodes '
                              '${episodes == 1 ? 'time' : 'times'}',
                    style: TextStyle(color: episodes == 0 ? null : scheme.error),
                  ),
                ],
              ),
            ),
            PopupMenuButton<int>(
              tooltip: 'Speed limit',
              initialValue: _limitKmh,
              onSelected: _setLimit,
              icon: const Icon(Icons.speed),
              itemBuilder: (_) => [
                for (final v in limitChoices)
                  PopupMenuItem(value: v, child: Text('Flag speeds over $v km/h')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _dur(Duration d, {bool short = false}) {
    if (short && d.inMinutes < 1) return '${d.inSeconds} s';
    if (d.inMinutes < 60) return '${d.inMinutes} min';
    final m = d.inMinutes % 60;
    return '${d.inHours} h${m == 0 ? '' : ' $m min'}';
  }
}
