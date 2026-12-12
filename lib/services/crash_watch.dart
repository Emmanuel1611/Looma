import 'dart:async';

import '../domain/entities/location_sample.dart';
import '../domain/logic/crash_detector.dart';
import 'crash_settings.dart';

/// Runs crash detection in the background service: feeds GPS speed and the
/// accelerometer to [CrashDetector], and after a suspected crash counts
/// down before sending an SOS on its own.
///
/// The accelerometer is only read, fast, while the car is moving, so it
/// costs no battery the rest of the day. Nothing happens unless the user
/// turned crash detection on.
class CrashWatch {
  CrashWatch({
    required this._accelerometer,
    required this._isEnabled,
    required this._answerSince,
    required this._showCountdown,
    required this._showOutcome,
    required this._sendSos,
    CrashDetector? detector,
    this.countdown = const Duration(seconds: 60),
    this.pollEvery = const Duration(seconds: 1),
    DateTime Function()? clock,
  }) : _detector = detector ?? CrashDetector(),
       _clock = clock ?? DateTime.now;

  /// Acceleration magnitudes in m/s², gravity included.
  final Stream<double> Function() _accelerometer;
  final Future<bool> Function() _isEnabled;
  final Future<CrashAnswer?> Function(DateTime since) _answerSince;
  final Future<void> Function(Duration left) _showCountdown;
  final Future<void> Function(String title, String body) _showOutcome;

  /// Sends the SOS check-in; returns the partner's name for the message.
  final Future<String> Function(CrashSuspicion crash) _sendSos;

  final CrashDetector _detector;
  final DateTime Function() _clock;
  final Duration countdown;
  final Duration pollEvery;

  StreamSubscription<double>? _accelSub;
  Timer? _ticker;
  bool _countingDown = false;
  bool _stopped = false;
  bool _starting = false;

  bool get isSampling => _accelSub != null;

  /// Called with every GPS fix the tracker gets.
  Future<void> onSample(LocationSample s) async {
    _detector.addSpeed(s.speed, s.recordedAt);
    await _updateSensor();
  }

  Future<void> _updateSensor() async {
    if (_stopped || _countingDown) return;
    final now = _clock();
    final needed = _detector.isDriving(now) || _detector.isWatching;
    if (needed && _accelSub == null && !_starting) {
      _starting = true;
      try {
        if (!await _isEnabled()) return;
        if (_stopped) return;
        _accelSub = _accelerometer().listen(
          (m) => _detector.addAcceleration(m, _clock()),
          onError: (Object _) {},
        );
        _ticker = Timer.periodic(pollEvery, (_) => _tick());
      } finally {
        _starting = false;
      }
    } else if (!needed && _accelSub != null) {
      await _stopSensor();
    }
  }

  Future<void> _stopSensor() async {
    _ticker?.cancel();
    _ticker = null;
    await _accelSub?.cancel();
    _accelSub = null;
  }

  Future<void> _tick() async {
    final crash = _detector.check(_clock());
    if (crash != null) {
      await _countdownThenSos(crash);
    } else {
      await _updateSensor();
    }
  }

  Future<void> _countdownThenSos(CrashSuspicion crash) async {
    _countingDown = true;
    await _stopSensor();
    try {
      final started = _clock();
      await _showCountdown(countdown);
      var answer = await _answerSince(started);
      while (answer == null && _clock().difference(started) < countdown && !_stopped) {
        await Future<void>.delayed(pollEvery);
        answer = await _answerSince(started);
      }
      if (_stopped) return;
      if (answer == CrashAnswer.ok) {
        await _showOutcome("Glad you're OK", 'No SOS was sent.');
        return;
      }
      try {
        final partner = await _sendSos(crash);
        await _showOutcome(
          'SOS sent to $partner',
          'They have your location. Open Looma to text or call for help.',
        );
      } on Object {
        await _showOutcome(
          "Couldn't send the SOS",
          'Call for help directly. Looma will keep trying when you have signal.',
        );
      }
    } finally {
      _countingDown = false;
    }
  }

  Future<void> stop() async {
    _stopped = true;
    await _stopSensor();
  }
}
