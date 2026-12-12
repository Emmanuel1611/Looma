import 'dart:async';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../domain/entities/location_sample.dart';
import '../domain/logic/power_profile.dart';

/// Abstraction over the GPS so the tracker can be unit tested.
abstract interface class PositionSource {
  /// Fixes for [profile]. Emits [LocationUnavailableException] as an error
  /// when GPS is off or location permission is gone.
  Stream<LocationSample> watch(PowerProfile profile);
  Future<LocationSample?> current(PowerProfile profile);

  /// Emits false when the phone's location services are turned off and
  /// true when they come back.
  Stream<bool> availabilityChanges();
}

/// GPS is switched off or Looma lost location permission.
class LocationUnavailableException implements Exception {
  const LocationUnavailableException(this.reason);
  final String reason;
  @override
  String toString() => 'LocationUnavailableException: $reason';
}

/// Abstraction over the battery so the tracker can be unit tested.
abstract interface class BatterySource {
  Future<int?> level();
  Future<bool> isCharging();
  Future<bool> isPowerSaveMode();

  /// Fires whenever the charging state changes.
  Stream<bool> chargingChanges();
}

class GeolocatorPositionSource implements PositionSource {
  const GeolocatorPositionSource();

  static LocationAccuracy _accuracy(TrackingAccuracy a) => switch (a) {
    TrackingAccuracy.high => LocationAccuracy.high,
    TrackingAccuracy.balanced => LocationAccuracy.medium,
    TrackingAccuracy.low => LocationAccuracy.low,
  };

  LocationSettings _settings(PowerProfile p) {
    if (defaultTargetPlatform == TargetPlatform.android) {
      // We already run inside our own foreground service, so geolocator's
      // own foreground notification is not needed here.
      return AndroidSettings(
        accuracy: _accuracy(p.accuracy),
        distanceFilter: p.distanceFilterMeters,
        intervalDuration: p.updateInterval,
      );
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return AppleSettings(
        accuracy: _accuracy(p.accuracy),
        distanceFilter: p.distanceFilterMeters,
        pauseLocationUpdatesAutomatically: true,
        activityType: ActivityType.other,
        allowBackgroundLocationUpdates: true,
        showBackgroundLocationIndicator: true,
      );
    }
    return LocationSettings(
      accuracy: _accuracy(p.accuracy),
      distanceFilter: p.distanceFilterMeters,
    );
  }

  static LocationSample _toSample(Position p) => LocationSample(
    lat: p.latitude,
    lng: p.longitude,
    accuracy: p.accuracy,
    speed: p.speed < 0 ? null : p.speed,
    heading: p.heading < 0 ? null : p.heading,
    recordedAt: p.timestamp,
  );

  @override
  Stream<LocationSample> watch(PowerProfile profile) =>
      Geolocator.getPositionStream(locationSettings: _settings(profile))
          .map(_toSample)
          .handleError((Object e) {
            if (e is LocationServiceDisabledException) {
              throw const LocationUnavailableException('location services off');
            }
            if (e is PermissionDeniedException) {
              throw const LocationUnavailableException('permission denied');
            }
            // Anything else (timeouts, transient errors) is swallowed.
          });

  @override
  Stream<bool> availabilityChanges() {
    if (kIsWeb) return const Stream.empty();
    return Geolocator.getServiceStatusStream().map((s) => s == ServiceStatus.enabled).distinct();
  }

  @override
  Future<LocationSample?> current(PowerProfile profile) async {
    try {
      final p = await Geolocator.getCurrentPosition(locationSettings: _settings(profile))
          .timeout(const Duration(seconds: 20));
      return _toSample(p);
    } on Object {
      final last = await Geolocator.getLastKnownPosition();
      return last == null ? null : _toSample(last);
    }
  }
}

class BatteryPlusSource implements BatterySource {
  BatteryPlusSource([Battery? battery]) : _battery = battery ?? Battery();

  final Battery _battery;

  static bool _charging(BatteryState s) => s == BatteryState.charging || s == BatteryState.full;

  @override
  Future<int?> level() async {
    try {
      return await _battery.batteryLevel;
    } on Object {
      return null;
    }
  }

  @override
  Future<bool> isCharging() async => _charging(await _battery.batteryState);

  @override
  Future<bool> isPowerSaveMode() async {
    try {
      return await _battery.isInBatterySaveMode;
    } on Object {
      return false;
    }
  }

  @override
  Stream<bool> chargingChanges() => _battery.onBatteryStateChanged.map(_charging).distinct();
}
