import '../../core/geo.dart';
import '../entities/check_in.dart';
import '../entities/saved_place.dart';

class GeofenceTransition {
  const GeofenceTransition(this.place, this.type, this.distanceMeters);

  final SavedPlace place;

  /// [CheckInType.arrival] or [CheckInType.departure].
  final CheckInType type;
  final double distanceMeters;
}

/// Turns a stream of positions into arrival/departure events.
///
/// * Hysteresis: you enter at `radius` but only leave beyond
///   `radius + exitMargin`, so standing on the boundary doesn't flap.
/// * Accuracy gate: a fix whose error radius is larger than the fence can't
///   prove you're inside it, so it can't trigger an arrival.
/// * First sighting of a place sets its state silently, so installing the app
///   at home doesn't announce "arrived at Home".
/// * Cooldown suppresses repeated arrivals at the same place.
class GeofenceEvaluator {
  GeofenceEvaluator({
    Map<String, bool>? initialState,
    Map<String, DateTime>? lastArrivals,
    this.cooldown = const Duration(minutes: 10),
  }) : _inside = {...?initialState},
       _lastArrival = {...?lastArrivals};

  final Duration cooldown;
  final Map<String, bool> _inside;
  final Map<String, DateTime> _lastArrival;

  Map<String, bool> get insideState => Map.unmodifiable(_inside);
  Map<String, DateTime> get lastArrivals => Map.unmodifiable(_lastArrival);

  static double exitMargin(SavedPlace p) {
    final margin = p.radiusMeters * 0.2;
    return margin < 25 ? 25 : margin;
  }

  List<GeofenceTransition> evaluate({
    required double lat,
    required double lng,
    required double? accuracy,
    required List<SavedPlace> places,
    required DateTime now,
  }) {
    final events = <GeofenceTransition>[];
    final ids = places.map((p) => p.id).toSet();
    _inside.removeWhere((id, _) => !ids.contains(id));
    _lastArrival.removeWhere((id, _) => !ids.contains(id));

    for (final place in places) {
      final d = distanceInMeters(lat, lng, place.lat, place.lng);
      final acc = accuracy ?? 0;
      final wasInside = _inside[place.id];

      final isInside = switch (wasInside) {
        true => d <= place.radiusMeters + exitMargin(place),
        _ => d <= place.radiusMeters && acc <= place.radiusMeters,
      };

      if (wasInside == null) {
        _inside[place.id] = isInside;
        continue;
      }
      if (isInside == wasInside) continue;
      _inside[place.id] = isInside;

      if (isInside) {
        final last = _lastArrival[place.id];
        _lastArrival[place.id] = now;
        if (last != null && now.difference(last) < cooldown) continue;
        events.add(GeofenceTransition(place, CheckInType.arrival, d));
      } else {
        events.add(GeofenceTransition(place, CheckInType.departure, d));
      }
    }
    return events;
  }
}
