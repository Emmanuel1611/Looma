import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Optional biometric app lock (fingerprint / face, with the device PIN as
/// a fallback). The preference is stored on the device only: it protects
/// this phone's UI and doesn't change what the partner can see.
class AppLockService {
  AppLockService([LocalAuthentication? auth]) : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;
  static const _key = 'appLock.enabled';

  Future<bool> isEnabled() async => (await SharedPreferences.getInstance()).getBool(_key) ?? false;

  Future<void> setEnabled(bool value) async =>
      (await SharedPreferences.getInstance()).setBool(_key, value);

  /// True when the phone has a screen lock we can verify against.
  Future<bool> isAvailable() async {
    try {
      return await _auth.isDeviceSupported();
    } on Object {
      return false;
    }
  }

  /// Shows the system biometric prompt. Returns true on success.
  Future<bool> authenticate({String reason = 'Unlock Looma'}) async {
    try {
      return await _auth.authenticate(localizedReason: reason, persistAcrossBackgrounding: true);
    } on LocalAuthException {
      return false;
    }
  }
}
