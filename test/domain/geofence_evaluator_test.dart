import 'package:flutter_test/flutter_test.dart';
import 'package:looma/domain/entities/check_in.dart';
import 'package:looma/domain/entities/saved_place.dart';
import 'package:looma/domain/logic/geofence_evaluator.dart';

const home = SavedPlace(
  id: 'home',
  name: 'Home',
  lat: 0.3,
  lng: 32.5,
  radiusMeters: 100,
  createdBy: 'a',
);
final t0 = DateTime(2026, 1, 1);

double latAt(double meters) => 0.3 + meters / 111195;

void main() {
  late GeofenceEvaluator g;
  setUp(() => g = GeofenceEvaluator());

  List<GeofenceTransition> at(double meters, {double acc = 10, Duration after = Duration.zero}) =>
      g.evaluate(lat: latAt(meters), lng: 32.5, accuracy: acc, places: [home], now: t0.add(after));

  test('first sighting sets state silently', () {
    expect(at(0), isEmpty);
    expect(g.insideState['home'], isTrue);
  });

  test('arrival then departure with hysteresis', () {
    at(500);
    final arrive = at(50, after: const Duration(minutes: 1));
    expect(arrive.single.type, CheckInType.arrival);
    // 110 m is outside the radius but inside the 25 m exit margin
    expect(at(110, after: const Duration(minutes: 2)), isEmpty);
    final leave = at(130, after: const Duration(minutes: 3));
    expect(leave.single.type, CheckInType.departure);
  });

  test('inaccurate fixes cannot trigger an arrival', () {
    at(500);
    expect(at(50, acc: 300), isEmpty);
    expect(g.insideState['home'], isFalse);
  });

  test('cooldown suppresses repeated arrivals', () {
    at(500);
    expect(at(0, after: const Duration(minutes: 1)), hasLength(1));
    expect(at(500, after: const Duration(minutes: 2)), hasLength(1)); // departure
    expect(at(0, after: const Duration(minutes: 4)), isEmpty); // within 10 min
    at(500, after: const Duration(minutes: 5));
    expect(at(0, after: const Duration(minutes: 20)).single.type, CheckInType.arrival);
  });

  test('deleted places are forgotten', () {
    at(0);
    g.evaluate(lat: 0, lng: 0, accuracy: 5, places: const [], now: t0);
    expect(g.insideState, isEmpty);
  });
}
