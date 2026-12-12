import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../core/stream_utils.dart';
import '../data/repositories/firestore_check_in_repository.dart';
import '../data/repositories/firestore_location_repository.dart';
import '../data/repositories/firestore_pause_repository.dart';
import '../data/repositories/firestore_place_repository.dart';
import '../data/repositories/firestore_space_repository.dart';
import '../data/repositories/firestore_trip_repository.dart';
import '../data/repositories/firestore_user_repository.dart';
import '../domain/entities/check_in.dart';
import '../domain/entities/location_sample.dart';
import '../domain/entities/space.dart';
import '../domain/logic/stale_location_monitor.dart';
import '../firebase_options.dart';
import 'geofence_service.dart';
import 'crash_settings.dart';
import 'crash_watch.dart';
import 'history_cleanup.dart';
import 'home_widget_updater.dart';
import 'location_tracker.dart';
import 'notification_service.dart';
import 'partner_activity_watcher.dart';
import 'platform_sources.dart';

/// UI-side controller for the persistent background isolate.
///
/// On Android this runs as a foreground service of type `location`
/// (see AndroidManifest.xml), which is what keeps GPS access alive after
/// the user swipes the app away.
class BackgroundLocationService {
  BackgroundLocationService([FlutterBackgroundService? service])
    : _service = service ?? FlutterBackgroundService();

  final FlutterBackgroundService _service;

  static const _stopEvent = 'stop';
  static const _statusEvent = 'status';
  static const _requestStatusEvent = 'requestStatus';

  /// Call once at app start, after notification channels exist.
  Future<void> configure() => _service.configure(
    androidConfiguration: AndroidConfiguration(
      onStart: backgroundEntryPoint,
      // Started explicitly after permissions are granted (Android 14
      // throws if a location FGS starts without them).
      autoStart: false,
      autoStartOnBoot: true,
      isForegroundMode: true,
      notificationChannelId: NotificationService.trackingChannelId,
      foregroundServiceNotificationId: NotificationService.trackingNotificationId,
      initialNotificationTitle: 'Looma is sharing your location',
      initialNotificationContent: 'Starting…',
      foregroundServiceTypes: [AndroidForegroundType.location],
    ),
    iosConfiguration: IosConfiguration(
      autoStart: false,
      onForeground: backgroundEntryPoint,
      onBackground: _iosBackground,
    ),
  );

  Future<bool> isRunning() => _service.isRunning();

  Future<bool> start() async {
    if (await _service.isRunning()) return true;
    return _service.startService();
  }

  Future<void> stop() async => _service.invoke(_stopEvent);

  Stream<TrackerStatus?> statusUpdates() {
    _service.invoke(_requestStatusEvent);
    return _service.on(_statusEvent).map(TrackerStatus.fromMap);
  }
}

@pragma('vm:entry-point')
Future<bool> _iosBackground(ServiceInstance service) async {
  // iOS background fetch window: nothing extra; continuous updates come from
  // the location stream with allowBackgroundLocationUpdates.
  return true;
}

/// Entry point of the background isolate. Must be top-level and annotated
/// so it survives tree shaking in release builds.
@pragma('vm:entry-point')
Future<void> backgroundEntryPoint(ServiceInstance service) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  final auth = FirebaseAuth.instance;
  final db = FirebaseFirestore.instance;

  final notifications = NotificationService();
  await notifications.initialize();

  // Auth state is persisted on disk and shared with the UI isolate.
  final uid =
      auth.currentUser?.uid ??
      (await auth
              .authStateChanges()
              .firstWhere((u) => u != null)
              .timeout(const Duration(seconds: 30), onTimeout: () => null))
          ?.uid;
  if (uid == null) {
    await service.stopSelf();
    return;
  }

  final users = FirestoreUserRepository(db);
  final spaces = FirestoreSpaceRepository(db);
  final checkIns = FirestoreCheckInRepository(db);
  final locations = FirestoreLocationRepository(db);

  // users/{uid}.spaceId -> spaces/{spaceId}, re-binding when it changes.
  final Stream<Space?> space = users
      .watchUser(uid)
      .map((u) => u?.spaceId)
      .distinct()
      .switchMap((id) => id == null ? Stream<Space?>.value(null) : spaces.watchSpace(id))
      .asBroadcastStream();

  // Crash detection (opt-in): accelerometer while driving, then a
  // 60-second "Are you OK?" countdown before an automatic SOS.
  String? crashSpaceId;
  String? crashPartnerId;
  LocationSample? lastFix;
  final crashSettings = CrashSettings();
  final crashSpaceSub = space.listen((s) {
    final active = s != null && s.isActive;
    crashSpaceId = active ? s.id : null;
    crashPartnerId = active ? s.partnerOf(uid) : null;
  }, onError: (Object _) {});
  Future<String> partnerName() async {
    final id = crashPartnerId;
    if (id == null) return 'your partner';
    final p = await users.watchUser(id).first.catchError((_) => null);
    return p?.displayName ?? 'your partner';
  }

  final crash = CrashWatch(
    accelerometer: () =>
        accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval)
            .map((e) => math.sqrt(e.x * e.x + e.y * e.y + e.z * e.z)),
    isEnabled: crashSettings.isEnabled,
    answerSince: crashSettings.answerSince,
    showCountdown: (left) async =>
        notifications.showCrashCountdown(partnerName: await partnerName(), left: left),
    showOutcome: notifications.showCrashOutcome,
    sendSos: (c) async {
      final spaceId = crashSpaceId;
      if (spaceId == null) throw StateError('Not paired');
      final fix = lastFix;
      await checkIns
          .create(
            spaceId: spaceId,
            uid: uid,
            type: CheckInType.sos,
            message: 'Possible car crash. No answer to "Are you OK?"',
            lat: fix?.lat,
            lng: fix?.lng,
            batteryLevel: fix?.batteryLevel,
          )
          .timeout(const Duration(seconds: 20));
      return partnerName();
    },
  );

  TrackerStatus? lastStatus;
  final tracker = LocationTracker(
    uid: uid,
    space: space,
    locations: locations,
    places: FirestorePlaceRepository(db),
    checkIns: checkIns,
    positions: const GeolocatorPositionSource(),
    battery: BatteryPlusSource(),
    geofences: GeofenceService(SharedPrefsGeofenceStore()),
    trips: FirestoreTripRepository(db),
    pauses: FirestorePauseRepository(db),
    onSample: (s) {
      lastFix = s;
      crash.onSample(s);
    },
    onStatus: (s) {
      lastStatus = s;
      service.invoke(BackgroundLocationService._statusEvent, s.toMap());
      if (service is AndroidServiceInstance) {
        notifications.updateTrackingStatus(
          s.active ? s.describe() : 'Waiting for your partner to join',
        );
      }
    },
  );

  // Partner arrivals / check-ins -> local notifications, even when the UI
  // is closed. Same ids as the UI isolate uses, so no duplicates.
  final watcher = PartnerActivityWatcher(checkIns);
  final startedAt = DateTime.now();
  final quiet = StaleLocationMonitor();
  final partnerSub = space
      .switchMap<(Space, CheckIn)>((s) {
        if (s == null || !s.isActive) return const Stream.empty();
        return watcher.watch(spaceId: s.id, myUid: uid, since: startedAt).map((c) => (s, c));
      })
      .listen((pair) async {
        final (s, checkIn) = pair;
        if (checkIn.type == CheckInType.sharingStopped ||
            checkIn.type == CheckInType.sharingPaused) {
          quiet.noteExplicitStop(checkIn.createdAt ?? DateTime.now());
        }
        final partnerId = s.partnerOf(uid);
        final partner = partnerId == null
            ? null
            : await users.watchUser(partnerId).first.catchError((_) => null);
        await notifications.showPartnerCheckIn(
          checkIn,
          partnerName: partner?.displayName ?? 'Your partner',
        );
      }, onError: (Object _) {});

  // Partner's phone gone quiet (off, dead, no signal, Looma killed):
  // there is no server on the free plan, so this phone watches for it.
  String? quietPartner;
  int? quietBattery;
  final quietSub = space
      .switchMap<LiveLocation?>((s) {
        final partnerId = s?.partnerOf(uid);
        if (s == null || !s.isActive || partnerId == null) return const Stream.empty();
        quietPartner = partnerId;
        return locations
            .watchLiveLocations(s.id)
            .map((all) => all.where((l) => l.uid == partnerId).firstOrNull);
      })
      .listen((l) {
        quiet.noteUpdate(l?.updatedAt, now: DateTime.now());
        quietBattery = l?.batteryLevel;
      }, onError: (Object _) {});
  final quietTimer = Timer.periodic(const Duration(minutes: 5), (_) async {
    final partnerId = quietPartner;
    final last = quiet.lastUpdate;
    if (partnerId == null || last == null || !quiet.check(DateTime.now())) return;
    final partner = await users.watchUser(partnerId).first.catchError((_) => null);
    await notifications.showPartnerQuiet(
      partnerUid: partnerId,
      partnerName: partner?.displayName ?? 'your partner',
      since: DateTime.now().difference(last),
      batteryLevel: quietBattery,
    );
  });

  // Spark has no TTL, so trim our own history older than 30 days, once a
  // day. Checked on (re)pairing and every few hours.
  final cleanup = HistoryCleanup(locations, SharedPrefsCleanupClockStore());
  String? activeSpaceId;
  Future<void> tidy() async {
    final id = activeSpaceId;
    if (id == null) return;
    try {
      await cleanup.runIfDue(spaceId: id, uid: uid);
    } on Object {
      // Offline or quota: try again next time.
    }
  }

  final cleanupSub = space.listen((s) {
    activeSpaceId = (s != null && s.isActive) ? s.id : null;
    tidy();
  }, onError: (Object _) {});
  final cleanupTimer = Timer.periodic(const Duration(hours: 6), (_) => tidy());

  // Home-screen widget: partner's place or distance, battery, last seen.
  final widget = PartnerWidgetFeed(
    uid: uid,
    space: space,
    users: users,
    locations: locations,
    places: FirestorePlaceRepository(db),
    pauses: FirestorePauseRepository(db),
    updater: PartnerWidgetUpdater(const HomeWidgetSink()),
  )..start();
  final widgetTimer = Timer.periodic(const Duration(minutes: 15), (_) => widget.refresh());

  await tracker.start();

  service.on(BackgroundLocationService._requestStatusEvent).listen((_) {
    final s = lastStatus;
    if (s != null) service.invoke(BackgroundLocationService._statusEvent, s.toMap());
  });

  service.on(BackgroundLocationService._stopEvent).listen((_) async {
    await partnerSub.cancel();
    await quietSub.cancel();
    quietTimer.cancel();
    await cleanupSub.cancel();
    cleanupTimer.cancel();
    await widget.stop();
    await crash.stop();
    await crashSpaceSub.cancel();
    widgetTimer.cancel();
    await tracker.stop();
    service.invoke(BackgroundLocationService._statusEvent, null);
    await service.stopSelf();
  });
}
