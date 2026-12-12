import 'dart:typed_data';
import 'dart:ui' show Color, DartPluginRegistrant;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../core/stable_hash.dart';
import '../domain/entities/check_in.dart';
import 'crash_settings.dart';
import 'muted_places_store.dart';

/// Handles taps on notification action buttons, in whichever isolate the
/// plugin calls it (a fresh one when the app is closed). The crash
/// countdown's buttons only record the answer; the background service,
/// which runs the countdown, reads it.
@pragma('vm:entry-point')
Future<void> onNotificationAction(NotificationResponse r) async {
  final answer = switch (r.actionId) {
    NotificationService.crashOkAction => CrashAnswer.ok,
    NotificationService.crashSosAction => CrashAnswer.sos,
    _ => null,
  };
  if (answer == null) return;
  DartPluginRegistrant.ensureInitialized();
  await CrashSettings().answer(answer);
}

/// Owns notification channels and partner-activity notifications.
///
/// Used from both the UI isolate and the background isolate. Notification
/// ids are derived from the check-in id with a stable hash, so if both
/// isolates react to the same check-in the second one replaces the first.
class NotificationService {
  NotificationService([FlutterLocalNotificationsPlugin? plugin, MutedPlacesStore? muted])
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
      _muted = muted ?? MutedPlacesStore();

  final FlutterLocalNotificationsPlugin _plugin;
  final MutedPlacesStore _muted;

  /// Arrivals and departures at a muted place stay in the feed but don't
  /// notify. Everything else, safety alerts above all, always notifies.
  static bool shouldNotify(CheckIn c, Set<String> mutedPlaceIds) {
    final placeEvent = c.type == CheckInType.arrival || c.type == CheckInType.departure;
    return !(placeEvent && c.placeId != null && mutedPlaceIds.contains(c.placeId));
  }

  static const trackingChannelId = 'looma_tracking';
  static const trackingNotificationId = 4242;
  static const activityChannelId = 'looma_partner_activity';
  static const sosChannelId = 'looma_sos';

  static const _trackingChannel = AndroidNotificationChannel(
    trackingChannelId,
    'Location sharing',
    description: 'Shown while Looma shares your location with your partner.',
    importance: Importance.low,
    showBadge: false,
  );

  static const _activityChannel = AndroidNotificationChannel(
    activityChannelId,
    'Partner activity',
    description: 'Arrivals, departures and check-ins from your partner.',
    importance: Importance.high,
  );

  static const _sosChannel = AndroidNotificationChannel(
    sosChannelId,
    'SOS alerts',
    description: 'Emergency alerts from your partner. Keep this loud.',
    importance: Importance.max,
    enableVibration: true,
  );

  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_bg_service_small'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: onNotificationAction,
      onDidReceiveBackgroundNotificationResponse: onNotificationAction,
    );
    final android = _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(_trackingChannel);
    await android?.createNotificationChannel(_activityChannel);
    await android?.createNotificationChannel(_sosChannel);
    _initialized = true;
  }

  Future<bool> requestPermission() async {
    final android = _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    final granted =
        await android?.requestNotificationsPermission() ??
        await ios?.requestPermissions(alert: true, sound: true, badge: true) ??
        false;
    return granted;
  }

  /// Updates the persistent foreground-service notification text.
  Future<void> updateTrackingStatus(String text) => _plugin.show(
    id: trackingNotificationId,
    title: 'Looma is sharing your location',
    body: text,
    notificationDetails: const NotificationDetails(
      android: AndroidNotificationDetails(
        trackingChannelId,
        'Location sharing',
        ongoing: true,
        onlyAlertOnce: true,
        showWhen: false,
        importance: Importance.low,
        priority: Priority.low,
      ),
    ),
  );

  Future<void> showPartnerCheckIn(CheckIn c, {required String partnerName}) async {
    if (c.type == CheckInType.arrival || c.type == CheckInType.departure) {
      if (!shouldNotify(c, await _muted.load())) return;
    }
    final (title, body) = describe(c, partnerName: partnerName);
    if (c.type == CheckInType.sos) return _showSos(c, title: title, body: body);
    return _plugin.show(
      id: stableHash(c.id),
      title: title,
      body: body,
      payload: c.id,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          activityChannelId,
          'Partner activity',
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.social,
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  }

  Future<void> _showSos(CheckIn c, {required String title, required String body}) => _plugin.show(
    id: stableHash(c.id),
    title: title,
    body: body,
    payload: c.id,
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        sosChannelId,
        'SOS alerts',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.alarm,
        visibility: NotificationVisibility.public,
        color: const Color(0xFFD32F2F),
        styleInformation: BigTextStyleInformation(body),
        vibrationPattern: Int64List.fromList([0, 800, 400, 800, 400, 800]),
        autoCancel: false,
      ),
      iOS: const DarwinNotificationDetails(interruptionLevel: InterruptionLevel.timeSensitive),
    ),
  );

  static const crashNotificationId = 9111;
  static const crashOkAction = 'crash_ok';
  static const crashSosAction = 'crash_sos';

  /// "Are you OK?" after a suspected crash, counting down to an automatic
  /// SOS. Loud, on the SOS channel, with the countdown in the header.
  Future<void> showCrashCountdown({required String partnerName, required Duration left}) {
    final until = DateTime.now().add(left);
    return _plugin.show(
      id: crashNotificationId,
      title: 'Were you in a crash?',
      body:
          'Looma will send an SOS with your location to $partnerName in '
          '${left.inSeconds} seconds unless you tap "I\'m OK".',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          sosChannelId,
          'SOS alerts',
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.alarm,
          visibility: NotificationVisibility.public,
          color: const Color(0xFFD32F2F),
          ongoing: true,
          autoCancel: false,
          when: until.millisecondsSinceEpoch,
          usesChronometer: true,
          chronometerCountDown: true,
          timeoutAfter: left.inMilliseconds + 5000,
          vibrationPattern: Int64List.fromList([0, 1000, 500, 1000, 500, 1000]),
          actions: const [
            AndroidNotificationAction(crashOkAction, "I'm OK"),
            AndroidNotificationAction(crashSosAction, 'Send SOS now'),
          ],
        ),
        iOS: const DarwinNotificationDetails(interruptionLevel: InterruptionLevel.timeSensitive),
      ),
    );
  }

  /// Replaces the countdown with what happened.
  Future<void> showCrashOutcome(String title, String body) => _plugin.show(
    id: crashNotificationId,
    title: title,
    body: body,
    notificationDetails: const NotificationDetails(
      android: AndroidNotificationDetails(
        activityChannelId,
        'Partner activity',
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(),
    ),
  );

  /// The partner's location hasn't updated for a while. One notification
  /// per partner, replaced rather than stacked.
  Future<void> showPartnerQuiet({
    required String partnerUid,
    required String partnerName,
    required Duration since,
    int? batteryLevel,
  }) {
    final hours = since.inMinutes >= 120 ? '${since.inHours} hours' : '${since.inMinutes} minutes';
    final battery = batteryLevel == null ? '' : ' Their battery was at $batteryLevel%.';
    return _plugin.show(
      id: stableHash('quiet:$partnerUid'),
      title: "We haven't heard from $partnerName's phone",
      body: 'No location update for $hours.$battery The phone may be off or out of signal.',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          activityChannelId,
          'Partner activity',
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.status,
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  }

  /// Human-readable title/body for a check-in. Shared with the feed UI.
  static (String, String) describe(CheckIn c, {required String partnerName}) {
    final battery = c.batteryLevel == null ? '' : ' · ${c.batteryLevel}% battery';
    final msg = c.message == null ? '' : ' "${c.message}"';
    return switch (c.type) {
      CheckInType.arrival => (
        '$partnerName arrived at ${c.placeName ?? 'a saved place'}',
        'Automatic arrival$battery',
      ),
      CheckInType.departure => (
        '$partnerName left ${c.placeName ?? 'a saved place'}',
        'Automatic departure$battery',
      ),
      CheckInType.manual => ('$partnerName checked in', 'Manual check-in$msg$battery'),
      CheckInType.request => (
        '$partnerName asked you to check in',
        c.message ?? 'Tap to let them know you are OK.',
      ),
      CheckInType.sos => (
        '🆘 $partnerName needs help',
        '${c.message ?? 'SOS sent'}${_where(c)}$battery',
      ),
      CheckInType.lowBattery => (
        "$partnerName's battery is low",
        '${c.batteryLevel ?? 'Under 15'}% left. Their location may stop updating soon.',
      ),
      CheckInType.sharingStopped => (
        '$partnerName stopped sharing location',
        'Turned off from the app$battery',
      ),
      CheckInType.tripStarted => (
        '$partnerName is heading to ${c.placeName ?? 'you'}',
        '${c.message ?? 'Trip shared'}$battery',
      ),
      CheckInType.tripArrived =>
        c.placeName == null
            ? ('$partnerName has arrived', 'Shared trip finished$battery')
            : ('$partnerName arrived at ${c.placeName}', 'Shared trip finished$battery'),
      CheckInType.sharingPaused => (
        '$partnerName paused location sharing',
        '${c.message ?? 'Paused'}$battery',
      ),
      CheckInType.sharingResumed => (
        '$partnerName is sharing location again',
        '${c.message ?? 'Resumed'}$battery',
      ),
      CheckInType.quickMessage => ('$partnerName: ${c.message ?? '❤️'}', 'Quick message'),
      CheckInType.locationOff => (
        "$partnerName's location is off",
        'GPS was turned off or permission removed$battery',
      ),
    };
  }

  static String _where(CheckIn c) {
    if (c.placeName != null) return ' · at ${c.placeName}';
    if (c.lat == null || c.lng == null) return '';
    return ' · ${c.lat!.toStringAsFixed(5)}, ${c.lng!.toStringAsFixed(5)}';
  }

  /// A map link anyone can open, for SMS and sharing.
  static String? mapLink(double? lat, double? lng) {
    if (lat == null || lng == null) return null;
    final la = lat.toStringAsFixed(6), lo = lng.toStringAsFixed(6);
    return 'https://www.openstreetmap.org/?mlat=$la&mlon=$lo#map=17/$la/$lo';
  }
}
