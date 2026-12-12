import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

enum LocationAccess { denied, foregroundOnly, always }

/// Walks the user through the permission ladder Android requires:
///
/// 1. ACCESS_FINE_LOCATION (while in use) — runtime dialog.
/// 2. ACCESS_BACKGROUND_LOCATION — Android 11+ won't show a dialog; the
///    request opens Settings where the user must pick "Allow all the time".
///    It may only be requested *after* step 1 is granted.
/// 3. POST_NOTIFICATIONS (Android 13+) — needed for the foreground-service
///    notification and partner alerts.
/// 4. Battery-optimisation exemption — optional, keeps OEM task killers
///    from stopping the service.
class PermissionService {
  const PermissionService();

  Future<bool> isLocationServiceEnabled() => Geolocator.isLocationServiceEnabled();

  Future<LocationAccess> locationAccess() async {
    if (await Permission.locationAlways.isGranted) return LocationAccess.always;
    if (await Permission.locationWhenInUse.isGranted) {
      return LocationAccess.foregroundOnly;
    }
    return LocationAccess.denied;
  }

  Future<LocationAccess> requestForeground() async {
    final status = await Permission.locationWhenInUse.request();
    return status.isGranted ? await locationAccess() : LocationAccess.denied;
  }

  /// Must be called only after [requestForeground] succeeded.
  Future<LocationAccess> requestBackground() async {
    await Permission.locationAlways.request();
    return locationAccess();
  }

  Future<bool> requestNotifications() async => (await Permission.notification.request()).isGranted;

  Future<bool> isIgnoringBatteryOptimizations() => Permission.ignoreBatteryOptimizations.isGranted;

  Future<bool> requestIgnoreBatteryOptimizations() async =>
      (await Permission.ignoreBatteryOptimizations.request()).isGranted;

  Future<bool> openSettings() => openAppSettings();
}
