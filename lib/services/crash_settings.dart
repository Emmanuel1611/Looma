import 'package:shared_preferences/shared_preferences.dart';

/// Crash-detection switch and the answer to the "Are you OK?" countdown.
///
/// Uses [SharedPreferencesAsync], which has no in-memory cache, because
/// three isolates touch these keys: the UI (switch), the notification
/// action handler (answer) and the background service (reads both).
class CrashSettings {
  CrashSettings([SharedPreferencesAsync? prefs]) : _prefs = prefs ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _prefs;

  static const _enabledKey = 'crash.enabled';
  static const _answerKey = 'crash.answer';

  /// Off until the user turns it on: it can misfire, and it sends an SOS.
  Future<bool> isEnabled() async => await _prefs.getBool(_enabledKey) ?? false;

  Future<void> setEnabled(bool on) => _prefs.setBool(_enabledKey, on);

  /// Records "I'm OK" ([CrashAnswer.ok]) or "Send SOS now".
  Future<void> answer(CrashAnswer a, {DateTime? at}) =>
      _prefs.setString(_answerKey, '${a.name}:${(at ?? DateTime.now()).millisecondsSinceEpoch}');

  /// The answer given after [since], if any.
  Future<CrashAnswer?> answerSince(DateTime since) async {
    final raw = await _prefs.getString(_answerKey);
    if (raw == null) return null;
    final [name, ms] = raw.split(':');
    final at = DateTime.fromMillisecondsSinceEpoch(int.tryParse(ms) ?? 0);
    if (at.isBefore(since)) return null;
    return CrashAnswer.values.asNameMap()[name];
  }
}

enum CrashAnswer { ok, sos }
