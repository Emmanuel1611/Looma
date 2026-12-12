/// Spots a likely car crash from the phone's accelerometer and GPS speed.
///
/// All three must happen, which keeps a dropped phone from setting it off:
/// 1. **Driving**: GPS speed of at least [minDrivingSpeed] in the
///    [drivingLookback] before the jolt.
/// 2. **Jolt**: acceleration of at least [impactThreshold] (gravity
///    included). Phones dropped on a car floor rarely pass 4 g while the
///    car's still moving; the next check catches the ones that do.
/// 3. **Stopped**: no GPS speed above [stoppedSpeed] from [settleDelay]
///    to [confirmWindow] after the jolt. A phone that falls off the seat
///    while you keep driving reports speed again within seconds.
///
/// Pure and clock-free: feed it timestamps, then call [check] once a second.
class CrashDetector {
  CrashDetector({
    this.impactThreshold = 4 * 9.81,
    this.minDrivingSpeed = 25 / 3.6,
    this.stoppedSpeed = 3,
    this.drivingLookback = const Duration(seconds: 30),
    this.settleDelay = const Duration(seconds: 10),
    this.confirmWindow = const Duration(seconds: 30),
    this.cooldown = const Duration(minutes: 10),
  });

  /// m/s², gravity included (4 g).
  final double impactThreshold;

  /// m/s (25 km/h).
  final double minDrivingSpeed;

  /// m/s. Faster than this after the jolt means the car kept going.
  final double stoppedSpeed;
  final Duration drivingLookback;
  final Duration settleDelay;
  final Duration confirmWindow;

  /// No second alarm this soon after one.
  final Duration cooldown;

  DateTime? _lastDrivingAt;
  DateTime? _impactAt;
  double _peak = 0;
  bool _movedAfter = false;
  DateTime? _lastAlarmAt;

  /// Whether the car was moving recently. Callers use this to sample the
  /// accelerometer fast only while driving, which saves battery.
  bool isDriving(DateTime now) =>
      _lastDrivingAt != null && now.difference(_lastDrivingAt!) <= drivingLookback;

  /// A jolt is waiting to be confirmed or dismissed.
  bool get isWatching => _impactAt != null;

  void addSpeed(double? speed, DateTime at) {
    if (speed == null || speed < 0) return;
    if (speed >= minDrivingSpeed) _lastDrivingAt = at;
    final impact = _impactAt;
    if (impact != null && speed > stoppedSpeed && at.difference(impact) >= settleDelay) {
      _movedAfter = true;
    }
  }

  /// One accelerometer reading as its magnitude, in m/s².
  void addAcceleration(double magnitude, DateTime at) {
    if (magnitude < impactThreshold) return;
    if (_lastAlarmAt != null && at.difference(_lastAlarmAt!) < cooldown) return;
    if (!isDriving(at)) return;
    if (_impactAt == null) {
      _impactAt = at;
      _movedAfter = false;
      _peak = magnitude;
    } else if (magnitude > _peak) {
      _peak = magnitude;
    }
  }

  /// Returns a [CrashSuspicion] once the stop is confirmed, then forgets
  /// the jolt. Returns null otherwise.
  CrashSuspicion? check(DateTime now) {
    final impact = _impactAt;
    if (impact == null) return null;
    if (_movedAfter) {
      _impactAt = null;
      return null;
    }
    if (now.difference(impact) < confirmWindow) return null;
    _impactAt = null;
    _lastAlarmAt = now;
    _lastDrivingAt = null;
    return CrashSuspicion(at: impact, peakG: _peak / 9.81);
  }
}

class CrashSuspicion {
  const CrashSuspicion({required this.at, required this.peakG});

  final DateTime at;
  final double peakG;
}
