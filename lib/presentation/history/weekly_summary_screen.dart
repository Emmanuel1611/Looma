import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/logic/drive_analyzer.dart';
import '../../domain/logic/weekly_summary.dart';
import '../providers.dart';
import 'history_screen.dart';

/// Seven days at a glance: distance per day, where the time went, driving.
class WeeklySummaryScreen extends ConsumerStatefulWidget {
  const WeeklySummaryScreen({super.key, this.showPartner = true});

  final bool showPartner;

  @override
  ConsumerState<WeeklySummaryScreen> createState() => _WeeklySummaryScreenState();
}

class _WeeklySummaryScreenState extends ConsumerState<WeeklySummaryScreen> {
  late bool _partner = widget.showPartner;

  /// How many weeks back from "the last 7 days".
  int _weeksBack = 0;
  Object? _loadedFor;
  Future<(WeeklySummary, int)>? _future;

  static DateTime _today() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  DateTime get _start {
    final t = _today();
    return DateTime(t.year, t.month, t.day - 6 - 7 * _weeksBack);
  }

  Future<(WeeklySummary, int)> _load() async {
    final limitKmh = (await SharedPreferences.getInstance()).getInt('drive.limitKmh') ?? 80;
    final uid = ref.read(authUidProvider).value;
    final space = ref.read(spaceProvider).value;
    final who = _partner ? space?.partnerOf(uid ?? '') : uid;
    final start = _start;
    final end = DateTime(start.year, start.month, start.day + 7);
    final points = (space == null || who == null)
        ? const <Never>[]
        : await ref
              .read(locationRepositoryProvider)
              .historyBetween(spaceId: space.id, uid: who, from: start, to: end, limit: 6000);
    final summary = const WeeklySummaryBuilder().build(
      points,
      start: start,
      now: DateTime.now(),
      speedLimit: fromKmh(limitKmh.toDouble()),
      places: ref.read(placesProvider).value ?? const [],
    );
    return (summary, limitKmh);
  }

  @override
  Widget build(BuildContext context) {
    final partnerName = ref.watch(partnerProvider).value?.displayName ?? 'Partner';
    final key = (
      _partner,
      _weeksBack,
      ref.watch(authUidProvider).value,
      ref.watch(spaceProvider).value?.id,
      ref.watch(placesProvider).value?.length,
    );
    if (_loadedFor != key) {
      _loadedFor = key;
      _future = _load();
    }
    final loc = MaterialLocalizations.of(context);
    final start = _start;
    final end = DateTime(start.year, start.month, start.day + 6);
    // History is kept for 30 days, so allow going back 3 weeks.
    final canGoBack = _weeksBack < 3;

    return Scaffold(
      appBar: AppBar(title: const Text('Weekly summary')),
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
                tooltip: 'Previous week',
                icon: const Icon(Icons.chevron_left),
                onPressed: canGoBack ? () => setState(() => _weeksBack++) : null,
              ),
              Text(
                _weeksBack == 0
                    ? 'Last 7 days'
                    : '${loc.formatShortMonthDay(start)} – ${loc.formatShortMonthDay(end)}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              IconButton(
                tooltip: 'Next week',
                icon: const Icon(Icons.chevron_right),
                onPressed: _weeksBack > 0 ? () => setState(() => _weeksBack--) : null,
              ),
            ],
          ),
          Expanded(
            child: FutureBuilder<(WeeklySummary, int)>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.hasError) {
                  return Center(child: Text('Could not load: ${snap.error}'));
                }
                final (s, limit) = snap.data!;
                if (s.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Nothing recorded this week.', textAlign: TextAlign.center),
                    ),
                  );
                }
                return _body(context, s, limit);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, WeeklySummary s, int limitKmh) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final loc = MaterialLocalizations.of(context);
    final maxDay = s.days.map((d) => d.distanceMeters).fold<double>(1, (a, b) => a > b ? a : b);
    final maxPlace = s.timeAtPlaces.isEmpty ? Duration.zero : s.timeAtPlaces.first.$2;
    final busiest = s.busiestDay;

    Widget stat(String value, String label) => Expanded(
      child: Column(
        children: [
          Text(value, style: theme.textTheme.titleLarge),
          Text(label, style: theme.textTheme.bodySmall, textAlign: TextAlign.center),
        ],
      ),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Row(
              children: [
                stat(_km(s.distanceMeters), 'travelled'),
                stat('${s.activeDays}/7', 'days out'),
                stat('${s.drives}', s.drives == 1 ? 'drive' : 'drives'),
              ],
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Distance per day', style: theme.textTheme.titleSmall),
                if (busiest != null)
                  Text(
                    'Busiest: ${loc.formatFullDate(busiest.date).split(',').first}, '
                    '${_km(busiest.distanceMeters)}',
                    style: theme.textTheme.bodySmall,
                  ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 140,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final d in s.days)
                        Expanded(
                          child: InkWell(
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    HistoryScreen(showPartner: _partner, initialDay: d.date),
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                if (d.distanceMeters > 0)
                                  Text(
                                    _kmShort(d.distanceMeters),
                                    style: theme.textTheme.labelSmall,
                                  ),
                                const SizedBox(height: 2),
                                Container(
                                  height: 100 * (d.distanceMeters / maxDay) + 2,
                                  margin: const EdgeInsets.symmetric(horizontal: 6),
                                  decoration: BoxDecoration(
                                    color: d.distanceMeters > 0
                                        ? scheme.primary
                                        : scheme.outlineVariant,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  loc.narrowWeekdays[d.date.weekday % 7],
                                  style: theme.textTheme.labelSmall,
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (s.timeAtPlaces.isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Time at places', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  for (final (name, time) in s.timeAtPlaces.take(6))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          SizedBox(width: 90, child: Text(name, overflow: TextOverflow.ellipsis)),
                          Expanded(
                            child: LinearProgressIndicator(
                              value: maxPlace.inMinutes == 0
                                  ? 0
                                  : time.inMinutes / maxPlace.inMinutes,
                              minHeight: 10,
                              borderRadius: BorderRadius.circular(5),
                              color: scheme.tertiary,
                              backgroundColor: scheme.tertiary.withValues(alpha: 0.15),
                            ),
                          ),
                          SizedBox(width: 70, child: Text(_dur(time), textAlign: TextAlign.end)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        if (s.drives > 0)
          Card(
            child: ListTile(
              leading: Icon(Icons.directions_car, color: scheme.primary),
              title: Text('${_km(s.driveMeters)} driven · top ${kmh(s.topSpeed).round()} km/h'),
              subtitle: Text(
                s.speedingEpisodes == 0
                    ? 'Stayed under $limitKmh km/h all week'
                    : 'Went over $limitKmh km/h ${s.speedingEpisodes} '
                          '${s.speedingEpisodes == 1 ? 'time' : 'times'}',
                style: TextStyle(color: s.speedingEpisodes == 0 ? null : scheme.error),
              ),
            ),
          ),
      ],
    );
  }

  static String _km(double m) =>
      m < 1000 ? '${m.round()} m' : '${(m / 1000).toStringAsFixed(1)} km';

  static String _kmShort(double m) =>
      m < 10000 ? (m / 1000).toStringAsFixed(1) : '${(m / 1000).round()}';

  static String _dur(Duration d) {
    if (d.inMinutes < 60) return '${d.inMinutes} min';
    final h = d.inMinutes / 60;
    return h < 10 ? '${h.toStringAsFixed(1)} h' : '${h.round()} h';
  }
}
