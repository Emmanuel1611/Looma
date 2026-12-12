/// Decides when to tell the partner that this phone's battery is low.
///
/// Fires once when the level drops below [threshold] while not charging,
/// then stays quiet until the phone is charging or back above [rearmAt].
/// That keeps a battery hovering around the threshold from sending a
/// stream of alerts.
class LowBatteryMonitor {
  LowBatteryMonitor({this.threshold = 15, this.rearmAt = 25}) : assert(rearmAt > threshold);

  final int threshold;
  final int rearmAt;

  bool _armed = true;

  bool get armed => _armed;

  /// Feed every battery reading. Returns true when an alert should be sent.
  bool update({required int? level, required bool isCharging}) {
    if (level == null) return false;
    if (isCharging || level >= rearmAt) {
      _armed = true;
      return false;
    }
    if (_armed && level < threshold) {
      _armed = false;
      return true;
    }
    return false;
  }
}
