import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../core/stable_hash.dart';
import '../domain/entities/check_in.dart';

/// Owns notification channels and partner-activity notifications.
///
/// Used from both the UI isolate and the background isolate. Notification
/// ids are derived from the check-in id with a stable hash, so if both
/// isolates react to the same check-in the second one replaces the first.
class NotificationService {
  NotificationService([FlutterLocalNotificationsPlugin? plugin])
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  static const trackingChannelId = 'looma_tracking';
  static const trackingNotificationId = 4242;
  static const activityChannelId = 'looma_partner_activity';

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

  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    final android = _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(_trackingChannel);
    await android?.createNotificationChannel(_activityChannel);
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

  Future<void> showPartnerCheckIn(CheckIn c, {required String partnerName}) {
    final (title, body) = describe(c, partnerName: partnerName);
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
    };
  }
}
