import 'package:shared_preferences/shared_preferences.dart';

/// Saved places whose arrival/departure notifications this phone hides.
/// The check-ins still appear in the feed; only the notification is skipped.
///
/// Read fresh each time: the background isolate has its own copy of
/// SharedPreferences, so a change made in the app must be reloaded.
class MutedPlacesStore {
  static const _key = 'alerts.mutedPlaces';

  Future<Set<String>> load() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    return (prefs.getStringList(_key) ?? const []).toSet();
  }

  Future<void> setMuted(String placeId, bool muted) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final ids = (prefs.getStringList(_key) ?? const []).toSet();
    muted ? ids.add(placeId) : ids.remove(placeId);
    await prefs.setStringList(_key, ids.toList()..sort());
  }
}
