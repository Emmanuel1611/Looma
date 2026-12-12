import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:looma/data/repositories/firestore_location_repository.dart';
import 'package:looma/data/repositories/firestore_pause_repository.dart';
import 'package:looma/data/repositories/firestore_place_repository.dart';
import 'package:looma/data/repositories/firestore_user_repository.dart';
import 'package:looma/domain/entities/location_sample.dart';
import 'package:looma/domain/entities/space.dart';
import 'package:looma/domain/logic/widget_status.dart';
import 'package:looma/services/home_widget_updater.dart';

class _Sink implements WidgetSink {
  final shown = <WidgetStatus>[];
  bool fail = false;

  @override
  Future<void> show(WidgetStatus status) async {
    if (fail) throw StateError('no widget');
    shown.add(status);
  }
}

void main() {
  test('updater skips identical text and retries after a failure', () async {
    final sink = _Sink();
    final u = PartnerWidgetUpdater(sink);
    const a = WidgetStatus(title: 'A', line1: 'At Home');
    await u.show(a);
    await u.show(const WidgetStatus(title: 'A', line1: 'At Home'));
    expect(sink.shown, [a]);
    sink.fail = true;
    const b = WidgetStatus(title: 'A', line1: 'Near you');
    await u.show(b);
    sink.fail = false;
    await u.show(b);
    expect(sink.shown, [a, b]);
  });

  test('feed follows the partner and resets when the space ends', () async {
    final db = FakeFirebaseFirestore();
    final users = FirestoreUserRepository(db);
    final locations = FirestoreLocationRepository(db);
    final places = FirestorePlaceRepository(db);
    await db.doc('users/p').set({'displayName': 'Amara', 'spaceId': 's'});
    await places.addPlace(
      spaceId: 's',
      uid: 'me',
      name: 'Home',
      lat: 0.3476,
      lng: 32.5825,
      radiusMeters: 150,
    );

    final space = StreamController<Space?>.broadcast();
    final sink = _Sink();
    final feed = PartnerWidgetFeed(
      uid: 'me',
      space: space.stream,
      users: users,
      locations: locations,
      places: places,
      pauses: FirestorePauseRepository(db),
      updater: PartnerWidgetUpdater(sink),
    )..start();
    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

    space.add(
      const Space(id: 's', memberIds: ['me', 'p'], createdBy: 'me', status: SpaceStatus.active),
    );
    await settle();
    expect(sink.shown.last.title, 'Amara');
    expect(sink.shown.last.line1, 'No location yet');

    await locations.publish(
      spaceId: 's',
      uid: 'p',
      sample: LocationSample(
        lat: 0.3477,
        lng: 32.5826,
        recordedAt: DateTime.now(),
        batteryLevel: 40,
      ),
      profile: 'balanced',
      appendHistory: false,
    );
    await settle();
    expect(sink.shown.last.line1, 'At Home');
    expect(sink.shown.last.line2, startsWith('🔋 40%'));

    await FirestorePauseRepository(db).pause(spaceId: 's', uid: 'p');
    await settle();
    expect(sink.shown.last.line1, 'Paused sharing');

    space.add(null);
    await settle();
    expect(sink.shown.last.title, 'Looma');
    await feed.stop();
    await space.close();
  });
}
