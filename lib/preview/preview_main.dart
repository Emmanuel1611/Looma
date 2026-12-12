// Design preview: renders each screen with sample data and no Firebase.
//
//   flutter run -d chrome -t lib/preview/preview_main.dart
//   then open ?screen=signin|pairing|map|checkins|places|permissions|history|week|sos|trip|pause|widget|crash
//
// Used to produce the screenshots in docs/screenshots. Not part of the app.
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../domain/entities/app_user.dart';
import '../domain/entities/check_in.dart';
import '../domain/entities/location_sample.dart';
import '../domain/entities/saved_place.dart';
import '../domain/entities/sharing_pause.dart';
import '../domain/entities/space.dart';
import '../domain/entities/trip.dart';
import '../domain/logic/power_profile.dart';
import '../domain/repositories/check_in_repository.dart';
import '../domain/repositories/location_repository.dart';
import '../presentation/auth/sign_in_screen.dart';
import '../presentation/history/history_screen.dart';
import '../presentation/history/weekly_summary_screen.dart';
import '../presentation/home/home_screen.dart';
import '../presentation/home/sharing_controller.dart';
import '../presentation/onboarding/permissions_screen.dart';
import '../presentation/pairing/pairing_screen.dart';
import '../domain/logic/widget_status.dart';
import '../presentation/sos/crash_detection_dialog.dart';
import '../presentation/providers.dart';
import '../services/location_tracker.dart';
import 'sample_photos.dart';

void main() {
  final screen = Uri.base.queryParameters['screen'] ?? 'map';
  final now = DateTime.now();

  const me = AppUser(uid: 'me', displayName: 'Emmanuel', spaceId: 's1', photoData: sampleMyPhoto);
  const partner = AppUser(
    uid: 'partner',
    displayName: 'Amara',
    spaceId: 's1',
    photoData: samplePartnerPhoto,
  );
  final pairing = screen == 'pairing';
  final space = pairing
      ? Space(
          id: 's1',
          memberIds: const ['me'],
          createdBy: 'me',
          status: SpaceStatus.pending,
          inviteCode: '482917',
          inviteExpiresAt: now.add(const Duration(hours: 23, minutes: 40)),
        )
      : const Space(
          id: 's1',
          memberIds: ['me', 'partner'],
          createdBy: 'me',
          status: SpaceStatus.active,
        );

  const home = SavedPlace(
    id: 'home',
    name: 'Home',
    lat: 0.3476,
    lng: 32.5825,
    radiusMeters: 150,
    createdBy: 'me',
  );
  const work = SavedPlace(
    id: 'work',
    name: 'Work',
    lat: 0.3418,
    lng: 32.5868,
    radiusMeters: 120,
    createdBy: 'partner',
  );
  const gym = SavedPlace(
    id: 'gym',
    name: 'Gym',
    lat: 0.3512,
    lng: 32.5761,
    radiusMeters: 100,
    createdBy: 'partner',
  );

  final live = [
    LiveLocation(
      uid: 'partner',
      lat: 0.3474,
      lng: 32.5828,
      accuracy: 12,
      batteryLevel: 68,
      updatedAt: now.subtract(const Duration(minutes: 2)),
    ),
    LiveLocation(
      uid: 'me',
      lat: 0.3421,
      lng: 32.5864,
      accuracy: 9,
      batteryLevel: 81,
      isCharging: true,
      updatedAt: now.subtract(const Duration(seconds: 20)),
    ),
  ];

  final checkIns = [
    if (screen == 'sos')
      CheckIn(
        id: 'c0',
        uid: 'partner',
        type: CheckInType.sos,
        message: 'SOS: I need help',
        lat: 0.34741,
        lng: 32.58282,
        batteryLevel: 41,
        createdAt: now.subtract(const Duration(minutes: 1)),
      ),
    if (screen == 'sos')
      CheckIn(
        id: 'c00',
        uid: 'partner',
        type: CheckInType.lowBattery,
        batteryLevel: 14,
        createdAt: now.subtract(const Duration(minutes: 3)),
      ),
    CheckIn(
      id: 'c1',
      uid: 'partner',
      type: CheckInType.arrival,
      placeId: 'home',
      placeName: 'Home',
      batteryLevel: 68,
      createdAt: now.subtract(const Duration(minutes: 4)),
    ),
    CheckIn(
      id: 'c2',
      uid: 'me',
      type: CheckInType.manual,
      message: 'Leaving work in 10 min',
      batteryLevel: 82,
      createdAt: now.subtract(const Duration(minutes: 18)),
      acknowledgedAt: now.subtract(const Duration(minutes: 15)),
      acknowledgedBy: 'partner',
    ),
    CheckIn(
      id: 'c3',
      uid: 'partner',
      type: CheckInType.request,
      message: 'Are you still at work?',
      createdAt: now.subtract(const Duration(minutes: 22)),
      acknowledgedAt: now.subtract(const Duration(minutes: 18)),
      acknowledgedBy: 'me',
    ),
    CheckIn(
      id: 'c4',
      uid: 'partner',
      type: CheckInType.departure,
      placeId: 'gym',
      placeName: 'Gym',
      batteryLevel: 74,
      createdAt: now.subtract(const Duration(hours: 1, minutes: 5)),
    ),
    CheckIn(
      id: 'c5',
      uid: 'me',
      type: CheckInType.arrival,
      placeId: 'work',
      placeName: 'Work',
      batteryLevel: 95,
      createdAt: now.subtract(const Duration(hours: 7)),
    ),
  ];

  final Widget body = switch (screen) {
    'signin' => const SignInScreen(),
    'pairing' => const PairingScreen(),
    'permissions' => const PermissionsScreen(),
    'checkins' || 'sos' => const HomeScreen(initialTab: 1),
    'places' => const HomeScreen(initialTab: 2),
    'history' => const HistoryScreen(),
    'week' => const WeeklySummaryScreen(),
    'crash' => const _OpenCrashDialog(),
    'widget' => _WidgetPreview(
      const WidgetStatusBuilder().build(
        paired: true,
        partnerName: partner.displayName,
        partner: live.first,
        me: live.last,
        places: const [gym, home, work],
        now: now,
      ),
      const WidgetStatusBuilder().build(
        paired: true,
        partnerName: partner.displayName,
        partner: LiveLocation(
          uid: 'partner',
          lat: 0.3621,
          lng: 32.6105,
          batteryLevel: 23,
          updatedAt: now.subtract(const Duration(minutes: 6)),
        ),
        me: live.last,
        places: const [gym, home, work],
        now: now,
      ),
    ),
    _ => const HomeScreen(),
  };

  runApp(
    ProviderScope(
      overrides: [
        authUidProvider.overrideWith((_) => Stream.value('me')),
        currentUserProvider.overrideWith((_) => Stream.value(me)),
        spaceProvider.overrideWith((_) => Stream.value(space)),
        partnerProvider.overrideWith((_) => Stream.value(pairing ? null : partner)),
        placesProvider.overrideWith((_) => Stream.value(const [gym, home, work])),
        liveLocationsProvider.overrideWith((_) => Stream.value(live)),
        checkInsProvider.overrideWith((_) => Stream.value(checkIns)),
        pausesProvider.overrideWith(
          (_) => Stream.value([
            if (screen == 'pause')
              SharingPause(uid: 'partner', until: now.add(const Duration(minutes: 45))),
          ]),
        ),
        tripsProvider.overrideWith(
          (_) => Stream.value([
            if (screen == 'trip')
              Trip(
                uid: 'partner',
                destName: 'Home',
                destPlaceId: 'home',
                destLat: home.lat,
                destLng: home.lng,
                arriveRadius: 150,
                status: TripStatus.active,
                startedAt: now.subtract(const Duration(minutes: 9)),
                etaAt: now.add(const Duration(minutes: 14)),
                remainingMeters: 4300,
              ),
          ]),
        ),
        trackerStatusProvider.overrideWith(
          (_) => Stream.value(
            TrackerStatus(
              active: true,
              profile: PowerProfile.high,
              batteryLevel: 81,
              isCharging: true,
              lastWriteAt: now,
              writes: 37,
            ),
          ),
        ),
        sharingControllerProvider.overrideWith(_PreviewSharing.new),
        checkInRepositoryProvider.overrideWithValue(_NoopCheckIns()),
        locationRepositoryProvider.overrideWithValue(
          _SampleHistory(home: home, gym: gym, work: work),
        ),
        mapBaseLayerProvider.overrideWithValue(const _SampleStreets()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: loomaTheme(Brightness.light),
        home: body,
      ),
    ),
  );
}

class _PreviewSharing extends SharingController {
  @override
  Future<SharingState> build() async =>
      const SharingState(running: true, blocker: SharingBlocker.none);
}

class _NoopCheckIns implements CheckInRepository {
  @override
  Stream<List<CheckIn>> watchCheckIns(String spaceId, {int limit = 50}) => const Stream.empty();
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
  }) async {}
  @override
  Future<void> acknowledge({
    required String spaceId,
    required String checkInId,
    required String uid,
  }) async {}
}

/// A believable day: home, a drive to the gym, work, then home again.
class _SampleHistory implements LocationRepository {
  _SampleHistory({required this.home, required this.gym, required this.work});
  final SavedPlace home, gym, work;

  @override
  Future<List<LocationSample>> historyBetween({
    required String spaceId,
    required String uid,
    required DateTime from,
    required DateTime to,
    int limit = 3000,
  }) async {
    final pts = <LocationSample>[];
    void leg(SavedPlace a, SavedPlace b, DateTime start, int minutes, {int? fastAt}) {
      for (var i = 0; i <= minutes; i++) {
        final f = i / minutes;
        // A gentle curve so the route doesn't look like a ruler.
        final bend = math.sin(f * math.pi) * 0.0012;
        pts.add(
          LocationSample(
            lat: a.lat + (b.lat - a.lat) * f + bend,
            lng: a.lng + (b.lng - a.lng) * f - bend,
            recordedAt: start.add(Duration(minutes: i)),
            speed: i == fastAt ? 24 : null,
          ),
        );
      }
    }

    // One sample day per calendar day in range, so the weekly view has data.
    for (
      var day = DateTime(from.year, from.month, from.day);
      day.isBefore(to);
      day = DateTime(day.year, day.month, day.day + 1)
    ) {
      DateTime at(int h, int m) => day.add(Duration(hours: h, minutes: m));
      final weekend = day.weekday >= 6;
      pts.add(LocationSample(lat: home.lat, lng: home.lng, recordedAt: at(0, 5)));
      leg(home, gym, at(weekend ? 9 : 6, 40), 12);
      if (!weekend) leg(gym, work, at(8, 5), 3, fastAt: day.weekday == 3 ? 2 : null);
      leg(weekend ? gym : work, home, at(weekend ? 11 : 17, 30), weekend ? 12 : 18);
    }
    return pts.where((p) => p.recordedAt.isBefore(DateTime.now())).toList();
  }

  @override
  Stream<List<LiveLocation>> watchLiveLocations(String spaceId) => const Stream.empty();
  @override
  Future<void> publish({
    required String spaceId,
    required String uid,
    required LocationSample sample,
    required String profile,
    required bool appendHistory,
  }) async {}
  @override
  Future<List<LocationSample>> recentHistory({
    required String spaceId,
    required String uid,
    int limit = 100,
  }) async => const [];
  @override
  Future<int> deleteHistoryBefore({
    required String spaceId,
    required String uid,
    required DateTime before,
    int maxPoints = 2000,
  }) async => 0;
}

/// Stand-in for map tiles (the preview has no tile server access).
class _SampleStreets extends StatelessWidget {
  const _SampleStreets();

  @override
  Widget build(BuildContext context) =>
      const SizedBox.expand(child: CustomPaint(painter: _StreetsPainter()));
}

class _StreetsPainter extends CustomPainter {
  const _StreetsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFF2EFE9));
    final rng = math.Random(7);
    // blocks
    final park = Paint()..color = const Color(0xFFD5E8C8);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(size.width * 0.05, size.height * 0.12, 120, 90),
        const Radius.circular(12),
      ),
      park,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(size.width * 0.62, size.height * 0.58, 140, 110),
        const Radius.circular(16),
      ),
      park,
    );
    final water = Paint()..color = const Color(0xFFBFDDF2);
    canvas.drawOval(Rect.fromLTWH(size.width * 0.7, -40, 220, 160), water);

    final minor = Paint()
      ..color = Colors.white
      ..strokeWidth = 7;
    for (var x = 0.0; x < size.width; x += 58 + rng.nextInt(30)) {
      canvas.drawLine(Offset(x, 0), Offset(x + rng.nextInt(30) - 15, size.height), minor);
    }
    for (var y = 0.0; y < size.height; y += 62 + rng.nextInt(30)) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y + rng.nextInt(30) - 15), minor);
    }
    final major = Paint()
      ..color = const Color(0xFFFFE3A3)
      ..strokeWidth = 12;
    final outline = Paint()
      ..color = const Color(0xFFE8C77A)
      ..strokeWidth = 15;
    for (final (a, b) in [
      (Offset(0, size.height * 0.33), Offset(size.width, size.height * 0.48)),
      (Offset(size.width * 0.38, 0), Offset(size.width * 0.52, size.height)),
      (Offset(0, size.height * 0.85), Offset(size.width, size.height * 0.62)),
    ]) {
      canvas.drawLine(a, b, outline);
      canvas.drawLine(a, b, major);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// A home screen with the Looma widget, drawn like
/// android/app/src/main/res/layout/looma_widget.xml.
class _WidgetPreview extends StatelessWidget {
  const _WidgetPreview(this.atPlace, this.onTheMove);

  final WidgetStatus atPlace;
  final WidgetStatus onTheMove;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF3A4E7A), Color(0xFF7A5C8E), Color(0xFFE09A86)],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(20, 80, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${DateTime.now().hour.toString().padLeft(2, '0')}:'
            '${DateTime.now().minute.toString().padLeft(2, '0')}',
            style: const TextStyle(color: Colors.white, fontSize: 56, fontWeight: FontWeight.w300),
          ),
          const SizedBox(height: 32),
          _tile(atPlace),
          const SizedBox(height: 16),
          _tile(onTheMove),
          const SizedBox(height: 24),
          const Text(
            'Long-press the home screen → Widgets → Looma',
            style: TextStyle(color: Colors.white70),
          ),
        ],
      ),
    ),
  );

  Widget _tile(WidgetStatus s) => Container(
    width: 260,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF8F7),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          s.title,
          style: const TextStyle(
            color: Color(0xFFB0174D),
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(s.line1, style: const TextStyle(color: Color(0xFF2B1A1F), fontSize: 14)),
        if (s.line2.isNotEmpty)
          Text(s.line2, style: const TextStyle(color: Color(0xFF6E5A60), fontSize: 12)),
      ],
    ),
  );
}

/// The map with the crash-detection dialog open on top.
class _OpenCrashDialog extends StatefulWidget {
  const _OpenCrashDialog();

  @override
  State<_OpenCrashDialog> createState() => _OpenCrashDialogState();
}

class _OpenCrashDialogState extends State<_OpenCrashDialog> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => editCrashDetection(context));
  }

  @override
  Widget build(BuildContext context) => const HomeScreen();
}
