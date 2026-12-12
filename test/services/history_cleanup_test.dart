import 'package:flutter_test/flutter_test.dart';
import 'package:looma/services/history_cleanup.dart';

import 'location_tracker_test.dart' show FakeLocations;

void main() {
  test('deletes points older than 30 days, at most once a day', () async {
    var now = DateTime(2026, 12, 12, 9);
    final locations = FakeLocations();
    final clock = InMemoryCleanupClockStore();
    final cleanup = HistoryCleanup(locations, clock, now: () => now);

    expect(await cleanup.runIfDue(spaceId: 's', uid: 'a'), 7);
    expect(locations.deletedBefore.single, DateTime(2026, 11, 12, 9));

    now = now.add(const Duration(hours: 5));
    expect(await cleanup.runIfDue(spaceId: 's', uid: 'a'), isNull);

    now = now.add(const Duration(hours: 20));
    expect(await cleanup.runIfDue(spaceId: 's', uid: 'a'), 7);
    expect(locations.deletedBefore.length, 2);
  });
}
