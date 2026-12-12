import 'package:shared_preferences/shared_preferences.dart';

import '../domain/repositories/location_repository.dart';

/// Where the last cleanup time is kept between runs.
abstract interface class CleanupClockStore {
  Future<DateTime?> lastRun();
  Future<void> setLastRun(DateTime t);
}

class SharedPrefsCleanupClockStore implements CleanupClockStore {
  static const _key = 'history.lastCleanup';

  @override
  Future<DateTime?> lastRun() async {
    final ms = (await SharedPreferences.getInstance()).getInt(_key);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  @override
  Future<void> setLastRun(DateTime t) async =>
      (await SharedPreferences.getInstance()).setInt(_key, t.millisecondsSinceEpoch);
}

class InMemoryCleanupClockStore implements CleanupClockStore {
  DateTime? value;
  @override
  Future<DateTime?> lastRun() async => value;
  @override
  Future<void> setLastRun(DateTime t) async => value = t;
}

/// Deletes this user's own breadcrumbs older than [retention].
///
/// Firestore's TTL policy would do this for free, but it needs the paid
/// Blaze plan. On Spark, each phone tidies its own trail instead, at most
/// once every [interval]. The rules only let people delete their own points.
class HistoryCleanup {
  HistoryCleanup(
    this._locations,
    this._clock, {
    this.retention = const Duration(days: 30),
    this.interval = const Duration(hours: 24),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final LocationRepository _locations;
  final CleanupClockStore _clock;
  final Duration retention;
  final Duration interval;
  final DateTime Function() _now;

  /// Returns the number of points deleted, or null when it wasn't due.
  Future<int?> runIfDue({required String spaceId, required String uid}) async {
    final now = _now();
    final last = await _clock.lastRun();
    if (last != null && now.difference(last) < interval) return null;
    final deleted = await _locations.deleteHistoryBefore(
      spaceId: spaceId,
      uid: uid,
      before: now.subtract(retention),
    );
    await _clock.setLastRun(now);
    return deleted;
  }
}
