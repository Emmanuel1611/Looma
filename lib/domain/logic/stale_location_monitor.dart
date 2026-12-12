/// Decides when the partner's location has gone quiet for too long.
///
/// A sharing phone refreshes its live location at least every 30 minutes,
/// even when it isn't moving (see `PowerProfile.heartbeat`). When nothing
/// arrives for [threshold], the phone is probably off, out of battery, has
/// GPS turned off, or the system killed Looma.
///
/// Fires once per quiet spell. It stays quiet when the partner said they
/// stopped sharing on purpose, since they already got a notification for
/// that.
class StaleLocationMonitor {
  StaleLocationMonitor({this.threshold = const Duration(minutes: 60)});

  final Duration threshold;

  DateTime? _lastUpdate;
  DateTime? _explicitStopAt;
  bool _alerted = false;

  DateTime? get lastUpdate => _lastUpdate;

  /// A new live-location timestamp from the partner.
  ///
  /// If the very first timestamp is already older than [threshold], the
  /// quiet spell started before we were watching (for example the phone
  /// just rebooted), so it is not announced again.
  void noteUpdate(DateTime? updatedAt, {required DateTime now}) {
    if (updatedAt == null) return;
    final last = _lastUpdate;
    if (last == null) {
      _lastUpdate = updatedAt;
      _alerted = now.difference(updatedAt) >= threshold;
    } else if (updatedAt.isAfter(last)) {
      _lastUpdate = updatedAt;
      _alerted = false;
    }
  }

  /// The partner sent a "stopped sharing" check-in at [at].
  void noteExplicitStop(DateTime at) => _explicitStopAt = at;

  /// Call periodically. Returns true when the partner should be flagged.
  bool check(DateTime now) {
    final last = _lastUpdate;
    if (last == null || _alerted) return false;
    final stop = _explicitStopAt;
    if (stop != null && !stop.isBefore(last)) return false;
    if (now.difference(last) < threshold) return false;
    _alerted = true;
    return true;
  }
}
