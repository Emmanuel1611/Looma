import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/entities/saved_place.dart';
import '../domain/logic/geofence_evaluator.dart';

/// Persists geofence inside/outside state on the device so a restart of the
/// background isolate doesn't re-announce arrivals, and so state changes
/// cost zero Firestore writes (only real transitions become check-ins).
abstract interface class GeofenceStateStore {
  Future<(Map<String, bool>, Map<String, DateTime>)> load(String key);
  Future<void> save(String key, Map<String, bool> inside, Map<String, DateTime> arrivals);
}

class SharedPrefsGeofenceStore implements GeofenceStateStore {
  @override
  Future<(Map<String, bool>, Map<String, DateTime>)> load(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('geofence:$key');
    if (raw == null) return (<String, bool>{}, <String, DateTime>{});
    final json = jsonDecode(raw) as Map<String, dynamic>;
    final inside = (json['inside'] as Map<String, dynamic>? ?? {}).map(
      (k, v) => MapEntry(k, v as bool),
    );
    final arrivals = (json['arrivals'] as Map<String, dynamic>? ?? {}).map(
      (k, v) => MapEntry(k, DateTime.fromMillisecondsSinceEpoch(v as int)),
    );
    return (inside, arrivals);
  }

  @override
  Future<void> save(String key, Map<String, bool> inside, Map<String, DateTime> arrivals) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'geofence:$key',
      jsonEncode({
        'inside': inside,
        'arrivals': arrivals.map((k, v) => MapEntry(k, v.millisecondsSinceEpoch)),
      }),
    );
  }
}

class InMemoryGeofenceStore implements GeofenceStateStore {
  final _data = <String, (Map<String, bool>, Map<String, DateTime>)>{};

  @override
  Future<(Map<String, bool>, Map<String, DateTime>)> load(String key) async =>
      _data[key] ?? (<String, bool>{}, <String, DateTime>{});

  @override
  Future<void> save(String key, Map<String, bool> inside, Map<String, DateTime> arrivals) async =>
      _data[key] = ({...inside}, {...arrivals});
}

/// Distance-based geofence checks against the couple's saved places.
///
/// Distance checks run on every fix we already receive for tracking, so
/// geofencing adds no extra GPS wake-ups.
class GeofenceService {
  GeofenceService(this._store);

  final GeofenceStateStore _store;
  GeofenceEvaluator? _evaluator;
  String? _key;
  List<SavedPlace> _places = const [];

  /// Binds to a user+space. State is keyed per pair so switching spaces
  /// starts fresh.
  Future<void> bind({required String uid, required String spaceId}) async {
    final key = '$uid:$spaceId';
    if (key == _key) return;
    final (inside, arrivals) = await _store.load(key);
    _key = key;
    _evaluator = GeofenceEvaluator(initialState: inside, lastArrivals: arrivals);
  }

  void updatePlaces(List<SavedPlace> places) => _places = places;

  Future<List<GeofenceTransition>> check({
    required double lat,
    required double lng,
    required double? accuracy,
    DateTime? now,
  }) async {
    final evaluator = _evaluator;
    final key = _key;
    if (evaluator == null || key == null || _places.isEmpty) return const [];
    final before = evaluator.insideState;
    final events = evaluator.evaluate(
      lat: lat,
      lng: lng,
      accuracy: accuracy,
      places: _places,
      now: now ?? DateTime.now(),
    );
    if (events.isNotEmpty || !_mapEquals(before, evaluator.insideState)) {
      await _store.save(key, evaluator.insideState, evaluator.lastArrivals);
    }
    return events;
  }

  static bool _mapEquals(Map<String, bool> a, Map<String, bool> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);
}
