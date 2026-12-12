import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:looma/domain/entities/check_in.dart';
import 'package:looma/domain/entities/location_sample.dart';
import 'package:looma/domain/entities/saved_place.dart';
import 'package:looma/domain/entities/sharing_pause.dart';
import 'package:looma/domain/entities/space.dart';
import 'package:looma/domain/entities/trip.dart';
import 'package:looma/domain/logic/power_profile.dart';
import 'package:looma/domain/repositories/check_in_repository.dart';
import 'package:looma/domain/repositories/location_repository.dart';
import 'package:looma/domain/repositories/pause_repository.dart';
import 'package:looma/domain/repositories/place_repository.dart';
import 'package:looma/domain/repositories/trip_repository.dart';
import 'package:looma/services/geofence_service.dart';
import 'package:looma/services/location_tracker.dart';
import 'package:looma/services/platform_sources.dart';

class FakeLocations implements LocationRepository {
  final published = <(LocationSample, bool)>[];
  @override
  Future<void> publish({
    required String spaceId,
    required String uid,
    required LocationSample sample,
    required String profile,
    required bool appendHistory,
  }) async => published.add((sample, appendHistory));
  @override
  Stream<List<LiveLocation>> watchLiveLocations(String spaceId) => const Stream.empty();
  @override
  Future<List<LocationSample>> recentHistory({
    required String spaceId,
    required String uid,
    int limit = 100,
  }) async => const [];

  final deletedBefore = <DateTime>[];
  @override
  Future<List<LocationSample>> historyBetween({
    required String spaceId,
    required String uid,
    required DateTime from,
    required DateTime to,
    int limit = 3000,
  }) async => const [];
  @override
  Future<int> deleteHistoryBefore({
    required String spaceId,
    required String uid,
    required DateTime before,
    int maxPoints = 2000,
  }) async {
    deletedBefore.add(before);
    return 7;
  }
}

class FakePlaces implements PlaceRepository {
  FakePlaces(this.places);
  final List<SavedPlace> places;
  @override
  Stream<List<SavedPlace>> watchPlaces(String spaceId) => Stream.value(places);
  @override
  Future<void> addPlace({
    required String spaceId,
    required String uid,
    required String name,
    required double lat,
    required double lng,
    required double radiusMeters,
  }) async {}
  @override
  Future<void> deletePlace({required String spaceId, required String placeId}) async {}
}

class FakeCheckIns implements CheckInRepository {
  final created = <(CheckInType, String?)>[];
  final batteries = <int?>[];
  @override
  Future<void> create({
    required String spaceId,
    required String uid,
    required CheckInType type,
    String? message,
    String? placeId,
    String? placeName,
    double? lat,
    double? lng,
    int? batteryLevel,
  }) async {
    created.add((type, placeName));
    batteries.add(batteryLevel);
  }

  @override
  Stream<List<CheckIn>> watchCheckIns(String spaceId, {int limit = 50}) => const Stream.empty();
  @override
  Future<void> acknowledge({
    required String spaceId,
    required String checkInId,
    required String uid,
  }) async {}
}

class FakeTrips implements TripRepository {
  final controller = StreamController<Trip?>.broadcast();
  final progress = <double>[];
  final finished = <TripStatus>[];
  @override
  Stream<Trip?> watchTrip(String spaceId, String uid) => controller.stream;
  @override
  Stream<List<Trip>> watchTrips(String spaceId) => const Stream.empty();
  @override
  Future<void> start({
    required String spaceId,
    required String uid,
    required String destName,
    required double destLat,
    required double destLng,
    required double arriveRadius,
    String? destPlaceId,
    DateTime? etaAt,
    double? remainingMeters,
  }) async {}
  @override
  Future<void> updateProgress({
    required String spaceId,
    required String uid,
    required DateTime etaAt,
    required double remainingMeters,
  }) async => progress.add(remainingMeters);
  @override
  Future<void> finish({
    required String spaceId,
    required String uid,
    required TripStatus status,
  }) async => finished.add(status);
}

class FakePauses implements PauseRepository {
  final controller = StreamController<SharingPause?>.broadcast();
  int resumed = 0;
  @override
  Stream<SharingPause?> watchPause(String spaceId, String uid) => controller.stream;
  @override
  Stream<List<SharingPause>> watchPauses(String spaceId) => const Stream.empty();
  @override
  Future<void> pause({required String spaceId, required String uid, DateTime? until}) async {}
  @override
  Future<void> resume({required String spaceId, required String uid}) async {
    resumed++;
    controller.add(null);
  }
}

class FakePositions implements PositionSource {
  final requested = <PowerProfile>[];
  final controller = StreamController<LocationSample>.broadcast();
  @override
  Stream<LocationSample> watch(PowerProfile profile) {
    requested.add(profile);
    return controller.stream;
  }

  @override
  Future<LocationSample?> current(PowerProfile profile) async => null;

  final availability = StreamController<bool>.broadcast();
  @override
  Stream<bool> availabilityChanges() => availability.stream;
}

class FakeBattery implements BatterySource {
  FakeBattery(this.lvl);
  int lvl;
  bool charging = false;
  final changes = StreamController<bool>.broadcast();
  @override
  Future<int?> level() async => lvl;
  @override
  Future<bool> isCharging() async => charging;
  @override
  Future<bool> isPowerSaveMode() async => false;
  @override
  Stream<bool> chargingChanges() => changes.stream;
}

const home = SavedPlace(
  id: 'h',
  name: 'Home',
  lat: 0.3,
  lng: 32.5,
  radiusMeters: 100,
  createdBy: 'a',
);
final t0 = DateTime(2026, 1, 1, 8);
LocationSample at(double meters, int seconds) => LocationSample(
  lat: 0.3 + meters / 111195,
  lng: 32.5,
  accuracy: 8,
  recordedAt: t0.add(Duration(seconds: seconds)),
);

const active = Space(id: 's1', memberIds: ['a', 'b'], createdBy: 'a', status: SpaceStatus.active);

void main() {
  late FakeLocations locations;
  late FakeCheckIns checkIns;
  late FakePositions positions;
  late FakeBattery battery;
  late FakeTrips trips;
  late FakePauses pauses;
  late StreamController<Space?> space;
  late LocationTracker tracker;

  setUp(() async {
    locations = FakeLocations();
    checkIns = FakeCheckIns();
    positions = FakePositions();
    battery = FakeBattery(80);
    trips = FakeTrips();
    pauses = FakePauses();
    space = StreamController<Space?>();
    tracker = LocationTracker(
      uid: 'a',
      space: space.stream,
      locations: locations,
      places: FakePlaces([home]),
      checkIns: checkIns,
      positions: positions,
      battery: battery,
      geofences: GeofenceService(InMemoryGeofenceStore()),
      trips: trips,
      pauses: pauses,
    );
    await tracker.start();
  });

  tearDown(() => tracker.stop());

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('does not track until the space is active', () async {
    space.add(const Space(id: 's1', memberIds: ['a'], createdBy: 'a', status: SpaceStatus.pending));
    await settle();
    expect(positions.requested, isEmpty);
    space.add(active);
    await settle();
    expect(positions.requested, [PowerProfile.high]);
  });

  test('a commute writes a handful of times and announces arrival', () async {
    space.add(active);
    await settle();
    // Start 2 km away, walk home at ~1.4 m/s, fix every 10 s.
    for (var i = 0; i <= 150; i++) {
      final meters = (2000 - i * 14).clamp(0, 2000).toDouble();
      await tracker.handleSample(at(meters, i * 10));
    }
    // 151 fixes; with 25 m / 20 s gating we expect roughly one write per 20 s
    // of walking, and nothing once we stop at home.
    expect(locations.published.length, lessThan(80));
    expect(locations.published.length, greaterThan(50));
    expect(checkIns.created, [(CheckInType.arrival, 'Home')]);
  });

  test('low battery switches to the saver profile', () async {
    space.add(active);
    await settle();
    battery.lvl = 12;
    battery.changes.add(false);
    await settle();
    await settle();
    expect(positions.requested.last, PowerProfile.saver);
  });

  test('ending the space stops tracking', () async {
    space.add(active);
    await settle();
    space.add(null);
    await settle();
    await tracker.handleSample(at(0, 0));
    expect(locations.published, isEmpty);
    expect(tracker.status.active, isFalse);
  });

  test('tells the partner once when the battery runs low', () async {
    space.add(active);
    await settle();
    battery.lvl = 14;
    battery.changes.add(false);
    await settle();
    await settle();
    battery.lvl = 12;
    battery.changes.add(false);
    await settle();
    await settle();
    expect(checkIns.created.map((c) => c.$1), [CheckInType.lowBattery]);
    expect(checkIns.batteries, [14]);

    // Charging re-arms it for the next time.
    battery.charging = true;
    battery.changes.add(true);
    await settle();
    await settle();
    battery.charging = false;
    battery.lvl = 10;
    battery.changes.add(false);
    await settle();
    await settle();
    expect(checkIns.created.map((c) => c.$1), [CheckInType.lowBattery, CheckInType.lowBattery]);
  });

  test('no low-battery alert while not sharing', () async {
    battery.lvl = 10;
    battery.changes.add(false);
    await settle();
    await settle();
    expect(checkIns.created, isEmpty);
  });

  test('GPS turned off is announced once, and again after it comes back', () async {
    space.add(active);
    await settle();
    await tracker.handleSample(at(0, 0));
    positions.availability.add(false);
    await settle();
    positions.controller.addError(const LocationUnavailableException('off'));
    await settle();
    await settle();
    expect(checkIns.created.map((c) => c.$1), [CheckInType.locationOff]);

    positions.availability.add(true);
    await settle();
    expect(positions.requested.length, 2, reason: 'GPS stream restarted');
    positions.availability.add(false);
    await settle();
    await settle();
    expect(checkIns.created.map((c) => c.$1), [CheckInType.locationOff, CheckInType.locationOff]);
  });

  test('ordinary GPS errors are not announced', () async {
    space.add(active);
    await settle();
    positions.controller.addError(TimeoutException('slow fix'));
    await settle();
    await settle();
    expect(checkIns.created, isEmpty);
  });

  test('a shared trip publishes ETA updates and announces arrival once', () async {
    space.add(active);
    await settle();
    // Heading to Home (at the origin) from 2 km north.
    trips.controller.add(
      Trip(
        uid: 'a',
        destName: 'Home',
        destPlaceId: 'h',
        destLat: home.lat,
        destLng: home.lng,
        arriveRadius: 100,
        status: TripStatus.active,
        startedAt: t0,
      ),
    );
    await settle();
    for (var i = 0; i <= 100; i++) {
      await tracker.handleSample(at((2000 - i * 25).clamp(0, 2000).toDouble(), i * 10));
    }
    expect(trips.progress, isNotEmpty);
    expect(trips.progress.first, greaterThan(trips.progress.last));
    expect(trips.finished, [TripStatus.arrived]);
    expect(checkIns.created.where((c) => c.$1 == CheckInType.tripArrived).toList(), [
      (CheckInType.tripArrived, 'Home'),
    ]);
  });

  test('while paused nothing is written, and alerts carry no position', () async {
    space.add(active);
    await settle();
    await tracker.handleSample(at(0, 0));
    final before = locations.published.length;
    pauses.controller.add(const SharingPause(uid: 'a'));
    await settle();
    expect(tracker.status.paused, isTrue);
    for (var i = 1; i <= 20; i++) {
      await tracker.handleSample(at(i * 200.0, i * 30));
    }
    expect(locations.published.length, before);
    expect(checkIns.created, isEmpty, reason: 'no place alerts while paused');

    battery.lvl = 10;
    battery.changes.add(false);
    await settle();
    await settle();
    expect(checkIns.created.map((c) => c.$1), [CheckInType.lowBattery]);

    // Resumed by hand: writing starts again.
    pauses.controller.add(null);
    await settle();
    await tracker.handleSample(at(5000, 900));
    expect(locations.published.length, greaterThan(before));
  });

  test('a timed pause that has run out resumes on its own and tells the partner', () async {
    space.add(active);
    await settle();
    pauses.controller.add(
      SharingPause(uid: 'a', until: DateTime.now().subtract(const Duration(seconds: 1))),
    );
    await settle();
    await settle();
    await settle();
    expect(pauses.resumed, 1);
    expect(checkIns.created.map((c) => c.$1), [CheckInType.sharingResumed]);
    expect(tracker.status.paused, isFalse);
  });
}
