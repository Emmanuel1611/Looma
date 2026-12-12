import 'dart:async';

import '../domain/entities/check_in.dart';
import '../domain/entities/location_sample.dart';
import '../domain/entities/sharing_pause.dart';
import '../domain/entities/space.dart';
import '../domain/entities/trip.dart';
import '../domain/logic/location_throttle.dart';
import '../domain/logic/low_battery_monitor.dart';
import '../domain/logic/power_profile.dart';
import '../domain/logic/trip_progress.dart';
import '../domain/repositories/check_in_repository.dart';
import '../domain/repositories/location_repository.dart';
import '../domain/repositories/pause_repository.dart';
import '../domain/repositories/place_repository.dart';
import '../domain/repositories/trip_repository.dart';
import 'geofence_service.dart';
import 'platform_sources.dart';

/// Snapshot of what the tracker is doing, sent to the UI and shown in the
/// foreground-service notification.
class TrackerStatus {
  const TrackerStatus({
    required this.active,
    required this.profile,
    this.batteryLevel,
    this.isCharging = false,
    this.lastWriteAt,
    this.lastWriteReason,
    this.writes = 0,
    this.skipped = 0,
    this.paused = false,
  });

  final bool active;
  final PowerProfile profile;
  final int? batteryLevel;
  final bool isCharging;
  final DateTime? lastWriteAt;
  final WriteReason? lastWriteReason;
  final int writes;
  final int skipped;

  /// Sharing is paused by the user: nothing is written.
  final bool paused;

  Map<String, Object?> toMap() => {
    'active': active,
    'profile': profile.name,
    'batteryLevel': batteryLevel,
    'isCharging': isCharging,
    'lastWriteAt': lastWriteAt?.millisecondsSinceEpoch,
    'lastWriteReason': lastWriteReason?.name,
    'writes': writes,
    'skipped': skipped,
    'paused': paused,
  };

  static TrackerStatus? fromMap(Map<String, dynamic>? m) {
    if (m == null) return null;
    final ts = m['lastWriteAt'] as int?;
    return TrackerStatus(
      active: m['active'] as bool? ?? false,
      profile: PowerProfile.values.asNameMap()[m['profile']] ?? PowerProfile.balanced,
      batteryLevel: m['batteryLevel'] as int?,
      isCharging: m['isCharging'] as bool? ?? false,
      lastWriteAt: ts == null ? null : DateTime.fromMillisecondsSinceEpoch(ts),
      lastWriteReason: WriteReason.values.asNameMap()[m['lastWriteReason']],
      writes: m['writes'] as int? ?? 0,
      skipped: m['skipped'] as int? ?? 0,
      paused: m['paused'] as bool? ?? false,
    );
  }

  String describe() {
    if (paused) return 'Paused. Your partner sees that sharing is paused.';
    final battery = batteryLevel == null ? '' : ' · $batteryLevel%${isCharging ? ' ⚡' : ''}';
    final mode = switch (profile) {
      PowerProfile.high => 'Precise',
      PowerProfile.balanced => 'Balanced',
      PowerProfile.saver => 'Battery saver',
    };
    return '$mode$battery · $writes updates';
  }
}

/// The engine that runs inside the background isolate.
///
/// Reads GPS and battery, picks a [PowerProfile], filters fixes through a
/// [LocationThrottle] before writing to Firestore, and turns geofence
/// transitions into arrival/departure check-ins.
///
/// All platform access goes through [PositionSource] and [BatterySource] so
/// this class is fully unit-testable.
class LocationTracker {
  LocationTracker({
    required this.uid,
    required Stream<Space?> space,
    required this._locations,
    required this._places,
    required this._checkIns,
    required this._positions,
    required this._battery,
    required this._geofences,
    this.onStatus,
    this.onSample,
    this.batteryPollInterval = const Duration(minutes: 5),
    this.maxGeofenceAccuracy = 200,
    LocationThrottle? throttle,
    StationaryDetector? stationary,
    LowBatteryMonitor? lowBattery,
    this._trips,
    this._pauses,
    TripProgressTracker? tripProgress,
  }) : _spaceStream = space,
       _tripProgress = tripProgress ?? TripProgressTracker(),
       _throttle = throttle ?? LocationThrottle(),
       _stationary = stationary ?? StationaryDetector(),
       _lowBattery = lowBattery ?? LowBatteryMonitor();

  final String uid;
  final Stream<Space?> _spaceStream;
  final LocationRepository _locations;
  final PlaceRepository _places;
  final CheckInRepository _checkIns;
  final PositionSource _positions;
  final BatterySource _battery;
  final GeofenceService _geofences;
  final LocationThrottle _throttle;
  final StationaryDetector _stationary;
  final LowBatteryMonitor _lowBattery;
  final TripRepository? _trips;
  final PauseRepository? _pauses;
  final TripProgressTracker _tripProgress;
  final void Function(TrackerStatus status)? onStatus;

  /// Every fix while sharing is on and not paused (crash detection).
  final void Function(LocationSample sample)? onSample;
  final Duration batteryPollInterval;

  /// Fixes worse than this can't reliably decide inside/outside a fence.
  final double maxGeofenceAccuracy;

  StreamSubscription<Space?>? _spaceSub;
  StreamSubscription<LocationSample>? _positionSub;
  StreamSubscription<dynamic>? _placesSub;
  StreamSubscription<bool>? _chargingSub;
  StreamSubscription<bool>? _availabilitySub;
  StreamSubscription<Trip?>? _tripSub;
  StreamSubscription<SharingPause?>? _pauseSub;
  SharingPause? _pause;
  Timer? _pauseTimer;
  Trip? _trip;
  Timer? _batteryTimer;
  Timer? _heartbeatTimer;

  String? _spaceId;
  PowerProfile? _profile;
  int? _batteryLevel;
  bool _isCharging = false;
  bool _powerSave = false;
  bool _isStationary = false;
  int _writes = 0;
  int _skipped = 0;
  DateTime? _lastWriteAt;
  WriteReason? _lastReason;
  LocationSample? _lastSample;
  bool _locationOffReported = false;
  Future<void> _queue = Future.value();

  PowerProfile? get profile => _profile;
  String? get spaceId => _spaceId;

  Future<void> start() async {
    await _refreshBattery();
    _chargingSub = _battery.chargingChanges().listen((_) => _refreshBattery());
    _batteryTimer = Timer.periodic(batteryPollInterval, (_) => _refreshBattery());
    _availabilitySub = _positions.availabilityChanges().listen(_onAvailability);
    _spaceSub = _spaceStream.listen(_onSpace);
  }

  Future<void> stop() async {
    await _spaceSub?.cancel();
    await _chargingSub?.cancel();
    await _availabilitySub?.cancel();
    _batteryTimer?.cancel();
    await _stopTracking();
    await _queue;
  }

  // ---------------------------------------------------------------- space

  Future<void> _onSpace(Space? space) async {
    final shouldTrack = space != null && space.isActive && space.memberIds.contains(uid);
    if (!shouldTrack) {
      await _stopTracking();
      return;
    }
    if (_spaceId == space.id && _positionSub != null) return;
    await _stopTracking();
    _spaceId = space.id;
    await _geofences.bind(uid: uid, spaceId: space.id);
    _placesSub = _places.watchPlaces(space.id).listen(_geofences.updatePlaces);
    _tripSub = _trips?.watchTrip(space.id, uid).listen(_onTrip, onError: (Object _) {});
    _pauseSub = _pauses?.watchPause(space.id, uid).listen(_onPause, onError: (Object _) {});
    _applyProfile(_selectProfile(), force: true);
    _checkLowBattery();
  }

  Future<void> _stopTracking() async {
    await _positionSub?.cancel();
    await _placesSub?.cancel();
    await _tripSub?.cancel();
    await _pauseSub?.cancel();
    _pauseTimer?.cancel();
    _pauseSub = null;
    _pause = null;
    _positionSub = null;
    _placesSub = null;
    _tripSub = null;
    _trip = null;
    _heartbeatTimer?.cancel();
    _spaceId = null;
    _emitStatus();
  }

  // -------------------------------------------------------------- profile

  PowerProfile _selectProfile() => PowerProfile.select(
    batteryLevel: _batteryLevel,
    isCharging: _isCharging,
    isStationary: _isStationary,
    isPowerSaveMode: _powerSave,
  );

  Future<void> _refreshBattery() async {
    _batteryLevel = await _battery.level();
    _isCharging = await _battery.isCharging();
    _powerSave = await _battery.isPowerSaveMode();
    if (_spaceId != null) {
      _applyProfile(_selectProfile());
      _checkLowBattery();
    }
    _emitStatus();
  }

  // ---------------------------------------------------------------- pause

  /// Visible for tests.
  bool isPausedAt(DateTime now) => _pause?.isActiveAt(now) ?? false;

  void _onPause(SharingPause? p) {
    final wasPaused = isPausedAt(DateTime.now());
    _pause = p;
    _pauseTimer?.cancel();
    final until = p?.until;
    if (p != null && until != null) {
      final left = until.difference(DateTime.now());
      if (left <= Duration.zero) {
        _enqueue(_autoResume);
      } else {
        _pauseTimer = Timer(left, () => _enqueue(_autoResume));
      }
    }
    if (wasPaused && p == null) _enqueue(_freshFix);
    _emitStatus();
  }

  /// The pause ran out: clear it, tell the partner, share a position now.
  Future<void> _autoResume() async {
    final p = _pause;
    final spaceId = _spaceId;
    if (p == null || spaceId == null || p.isActiveAt(DateTime.now())) return;
    _pause = null;
    _emitStatus();
    try {
      await _pauses?.resume(spaceId: spaceId, uid: uid);
      await _checkIns.create(
        spaceId: spaceId,
        uid: uid,
        type: CheckInType.sharingResumed,
        message: 'Pause ended',
        batteryLevel: _batteryLevel,
      );
    } on Object {
      // Offline: queued by Firestore.
    }
    await _freshFix();
  }

  Future<void> _freshFix() async {
    final profile = _profile;
    if (profile == null || _spaceId == null) return;
    final s = await _positions.current(profile);
    if (s != null) await _onSample(s);
  }

  // ---------------------------------------------------------------- trips

  void _onTrip(Trip? t) {
    final previous = _trip;
    if (t == null || !t.isActive || previous?.startedAt != t.startedAt) _tripProgress.reset();
    _trip = t;
  }

  Future<void> _checkTrip(String spaceId, LocationSample s) async {
    final trip = _trip;
    final repo = _trips;
    if (trip == null || repo == null || !trip.isActive) return;
    try {
      switch (_tripProgress.onSample(trip, s)) {
        case TripNoChange():
          break;
        case TripProgressUpdate(:final etaAt, :final remainingMeters):
          await repo.updateProgress(
            spaceId: spaceId,
            uid: uid,
            etaAt: etaAt,
            remainingMeters: remainingMeters,
          );
        case TripArrived():
          // Mark it locally first so a second fix can't announce it twice.
          _trip = null;
          await repo.finish(spaceId: spaceId, uid: uid, status: TripStatus.arrived);
          await _checkIns.create(
            spaceId: spaceId,
            uid: uid,
            type: CheckInType.tripArrived,
            placeId: trip.destPlaceId,
            // Heading to the partner has no place: "arrived" says enough.
            placeName: trip.destPlaceId == null ? null : trip.destName,
            lat: s.lat,
            lng: s.lng,
            batteryLevel: s.batteryLevel,
          );
        case TripExpired():
          _trip = null;
          await repo.finish(spaceId: spaceId, uid: uid, status: TripStatus.cancelled);
      }
    } on Object {
      // Offline: Firestore queues the write; anything else is non-fatal.
    }
  }

  // --------------------------------------------------------------- alerts

  /// Only evaluated while sharing, so an alert can't be swallowed while
  /// there's no space to post it to.
  void _checkLowBattery() {
    if (_lowBattery.update(level: _batteryLevel, isCharging: _isCharging)) {
      _enqueue(() => _announce(CheckInType.lowBattery));
    }
  }

  void _onAvailability(bool available) {
    if (available) {
      _locationOffReported = false;
      // The old GPS stream may have closed with the error; start a new one.
      if (_spaceId != null) _applyProfile(_selectProfile(), force: true);
    } else {
      _onLocationUnavailable();
    }
  }

  void _onLocationUnavailable() {
    if (_locationOffReported || _spaceId == null) return;
    _locationOffReported = true;
    _enqueue(() => _announce(CheckInType.locationOff));
  }

  /// Posts an automatic check-in with the last known position.
  Future<void> _announce(CheckInType type) async {
    final spaceId = _spaceId;
    if (spaceId == null) return;
    // Never reveal a position while sharing is paused.
    final last = isPausedAt(DateTime.now()) ? null : _lastSample;
    try {
      await _checkIns.create(
        spaceId: spaceId,
        uid: uid,
        type: type,
        lat: last?.lat,
        lng: last?.lng,
        batteryLevel: _batteryLevel,
      );
    } on Object {
      // Offline writes are queued by Firestore; anything else is non-fatal.
    }
  }

  /// Re-subscribes the GPS stream only when the profile actually changes:
  /// resubscribing is itself a battery cost.
  void _applyProfile(PowerProfile next, {bool force = false}) {
    if (!force && next == _profile && _positionSub != null) return;
    _profile = next;
    _positionSub?.cancel();
    _positionSub = _positions
        .watch(next)
        .listen(
          (s) => _enqueue(() => _onSample(s)),
          onError: (Object e) {
            // Keep the heartbeat alive either way; tell the partner only
            // when GPS is off or permission is gone.
            if (e is LocationUnavailableException) _onLocationUnavailable();
          },
        );
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(next.heartbeat, (_) => _enqueue(_heartbeat));
    _emitStatus();
  }

  // -------------------------------------------------------------- samples

  void _enqueue(Future<void> Function() job) {
    _queue = _queue.then((_) => job()).catchError((Object _) {});
  }

  Future<void> _heartbeat() async {
    final profile = _profile;
    if (profile == null || _spaceId == null) return;
    final last = _lastWriteAt;
    if (last != null && DateTime.now().difference(last) < profile.heartbeat) return;
    final s = await _positions.current(profile);
    if (s != null) await _onSample(s);
  }

  /// Visible for tests: process one fix as if it came from the GPS stream.
  Future<void> handleSample(LocationSample raw) => _onSample(raw);

  Future<void> _onSample(LocationSample raw) async {
    final spaceId = _spaceId;
    final profile = _profile;
    if (spaceId == null || profile == null) return;
    if (isPausedAt(DateTime.now())) {
      // Paused: no live location, history, place alerts or trip updates.
      _skipped++;
      _emitStatus();
      return;
    }

    final sample = LocationSample(
      lat: raw.lat,
      lng: raw.lng,
      recordedAt: raw.recordedAt,
      accuracy: raw.accuracy,
      speed: raw.speed,
      heading: raw.heading,
      batteryLevel: _batteryLevel,
      isCharging: _isCharging,
    );
    _lastSample = sample;
    onSample?.call(sample);
    _locationOffReported = false;

    final decision = _throttle.evaluate(sample, profile);
    if (decision.shouldWrite) {
      try {
        await _locations.publish(
          spaceId: spaceId,
          uid: uid,
          sample: sample,
          profile: profile.name,
          appendHistory: decision.appendHistory,
        );
        _throttle.markWritten(sample);
        _writes++;
        _lastWriteAt = DateTime.now();
        _lastReason = decision.reason;
      } on Object {
        // Offline: Firestore queues writes locally; if it throws (e.g. the
        // space ended) we simply retry on the next fix.
      }
    } else {
      _skipped++;
    }

    await _checkGeofences(spaceId, sample);
    await _checkTrip(spaceId, sample);

    final stationary = _stationary.update(sample);
    if (stationary != _isStationary) {
      _isStationary = stationary;
      _applyProfile(_selectProfile());
    }
    _emitStatus();
  }

  Future<void> _checkGeofences(String spaceId, LocationSample s) async {
    if ((s.accuracy ?? 0) > maxGeofenceAccuracy) return;
    final events = await _geofences.check(
      lat: s.lat,
      lng: s.lng,
      accuracy: s.accuracy,
      now: s.recordedAt,
    );
    for (final e in events) {
      try {
        await _checkIns.create(
          spaceId: spaceId,
          uid: uid,
          type: e.type,
          placeId: e.place.id,
          placeName: e.place.name,
          lat: s.lat,
          lng: s.lng,
          batteryLevel: s.batteryLevel,
        );
      } on Object {
        // Non-fatal; state is already persisted so we won't spam retries.
      }
    }
  }

  TrackerStatus get status => TrackerStatus(
    active: _spaceId != null && _positionSub != null,
    profile: _profile ?? _selectProfile(),
    batteryLevel: _batteryLevel,
    isCharging: _isCharging,
    lastWriteAt: _lastWriteAt,
    lastWriteReason: _lastReason,
    writes: _writes,
    skipped: _skipped,
    paused: isPausedAt(DateTime.now()),
  );

  void _emitStatus() => onStatus?.call(status);
}
