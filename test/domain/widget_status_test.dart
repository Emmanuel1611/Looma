import 'package:flutter_test/flutter_test.dart';
import 'package:looma/domain/entities/location_sample.dart';
import 'package:looma/domain/entities/saved_place.dart';
import 'package:looma/domain/entities/sharing_pause.dart';
import 'package:looma/domain/logic/widget_status.dart';

void main() {
  const b = WidgetStatusBuilder();
  final now = DateTime(2026, 12, 12, 18, 30); // a Saturday
  const home = SavedPlace(
    id: 'h',
    name: 'Home',
    lat: 0.3476,
    lng: 32.5825,
    radiusMeters: 150,
    createdBy: 'a',
  );
  const district = SavedPlace(
    id: 'd',
    name: 'Kololo',
    lat: 0.3476,
    lng: 32.5825,
    radiusMeters: 2000,
    createdBy: 'a',
  );
  LiveLocation at(double lat, double lng, {int? battery, bool charging = false, DateTime? t}) =>
      LiveLocation(
        uid: 'p',
        lat: lat,
        lng: lng,
        batteryLevel: battery,
        isCharging: charging,
        updatedAt: t,
      );

  test('unpaired asks to invite the partner', () {
    final s = b.build(paired: false, now: now);
    expect(s.title, 'Looma');
    expect(s.line1, contains('Invite'));
  });

  test('names the smallest place the partner is in, with battery and time', () {
    final s = b.build(
      paired: true,
      partnerName: ' Amara ',
      partner: at(0.3477, 32.5826, battery: 54, t: DateTime(2026, 12, 12, 14, 5)),
      places: const [district, home],
      now: now,
    );
    expect(s, const WidgetStatus(title: 'Amara', line1: 'At Home', line2: '🔋 54% · Seen 14:05'));
  });

  test('outside places it shows distance from me', () {
    final me = at(0.3476, 32.5825);
    // ~0.01° latitude ≈ 1.1 km.
    final far = b.build(paired: true, partner: at(0.3576, 32.5825), me: me, now: now);
    expect(far.title, 'Your partner');
    expect(far.line1, '1.1 km from you');
    expect(
      b.build(paired: true, partner: at(0.3496, 32.5825), me: me, now: now).line1,
      '220 m from you',
    );
    expect(b.build(paired: true, partner: at(0.3477, 32.5825), me: me, now: now).line1, 'Near you');
    expect(
      b.build(paired: true, partner: at(0.5476, 32.5825), me: me, now: now).line1,
      '22 km from you',
    );
  });

  test('charging, older times and missing data', () {
    final s = b.build(
      paired: true,
      partner: at(1, 1, battery: 80, charging: true, t: DateTime(2026, 12, 10, 9, 0)),
      now: now,
    );
    expect(s.line1, 'Location shared');
    expect(s.line2, '⚡ 80% · Seen Thu 09:00');
    expect(
      b
          .build(
            paired: true,
            partner: at(1, 1, t: DateTime(2026, 11, 2, 9)),
            now: now,
          )
          .line2,
      'Seen 2 Nov',
    );
    expect(b.build(paired: true, partnerName: 'Amara', now: now).line1, 'No location yet');
  });

  test('a pause wins over the location until it runs out', () {
    final until = DateTime(2026, 12, 12, 20, 0);
    final paused = b.build(
      paired: true,
      partnerName: 'Amara',
      partner: at(0.3477, 32.5826),
      places: const [home],
      partnerPause: SharingPause(uid: 'p', until: until),
      now: now,
    );
    expect(paused.line1, 'Paused sharing');
    expect(paused.line2, 'Until 20:00');
    expect(
      b
          .build(
            paired: true,
            partnerPause: const SharingPause(uid: 'p'),
            now: now,
          )
          .line2,
      'Until they turn it back on',
    );
    final expired = b.build(
      paired: true,
      partner: at(0.3477, 32.5826),
      places: const [home],
      partnerPause: SharingPause(uid: 'p', until: until),
      now: until.add(const Duration(minutes: 1)),
    );
    expect(expired.line1, 'At Home');
  });
}
