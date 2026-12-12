# Architecture

```
lib/
  core/            paths, geo math, stream helpers (no Flutter deps)
  domain/
    entities/      AppUser, Space, SavedPlace, LocationSample/LiveLocation, CheckIn
    repositories/  interfaces only
    logic/         pure Dart: InviteCode, PowerProfile, LocationThrottle,
                   StationaryDetector, GeofenceEvaluator
  data/
    mappers/       Firestore <-> entities
    repositories/  Firebase implementations (pairing transaction lives here)
  services/
    background_location_service.dart  foreground service + isolate entry point
    location_tracker.dart             GPS + battery -> throttle -> Firestore, geofences
    geofence_service.dart             distance checks + on-device state
    notification_service.dart         channels, FGS notification, partner alerts
    partner_activity_watcher.dart     new partner check-ins -> events
    permission_service.dart           Android permission ladder
    platform_sources.dart             geolocator / battery_plus adapters
  presentation/    Riverpod providers + screens (auth, pairing, map, places, check-ins)
```

Dependencies point inward: presentation → services → domain ← data. `domain/` and `LocationTracker` never import plugins. They talk to `PositionSource` and `BatterySource`, which keeps them unit-testable (see `test/`).

## Background location pipeline (Android)

1. `PermissionsScreen` shows a prominent disclosure. It then requests FINE, then BACKGROUND ("Allow all the time"), then POST_NOTIFICATIONS, and optionally a battery-optimisation exemption.
2. `BackgroundLocationService.start()` starts `flutter_background_service` as a **foreground service of type `location`**. Its `@pragma('vm:entry-point') backgroundEntryPoint` runs in a separate isolate that survives the UI being closed, and restarts on boot.
3. The isolate initialises Firebase, reads the persisted auth session, and follows `users/{uid}.spaceId` → `spaces/{id}`. It tracks only while the space is `active`.
4. `LocationTracker` picks a `PowerProfile` from battery level, charging state, OS power-saver mode and motion:

   | profile | when | accuracy | OS distance filter | min write gap | heartbeat |
   |---|---|---|---|---|---|
   | high | charging, or ≥50 % and moving | high | 25 m | 20 s | 10 min |
   | balanced | 20–50 % moving, or ≥50 % stationary | medium | 60 m | 60 s | 15 min |
   | saver | <20 %, power-saver, or 20–50 % stationary | low | 150 m | 3 min | 30 min |

   The GPS stream is re-subscribed only when the profile changes. Battery is polled every 5 min and on every plug/unplug.
5. Each fix goes through `LocationThrottle`. It is written only if it moved more than *both* the profile filter and the fix's own accuracy radius, *and* the minimum write gap has elapsed. Exceptions are a heartbeat (live doc only, no history) or a battery drop of 10 points or more. GPS jitter while sitting still produces zero writes. In the test commute (a 2 km walk, 151 fixes) the tracker writes 72 times, and once you stop it drops to one heartbeat every 10 to 30 minutes.
6. Every fix is also checked against saved places (`GeofenceEvaluator`, with hysteresis, an accuracy gate and a cooldown). Transitions become `arrival` or `departure` check-ins.
7. The same isolate listens to partner check-ins and posts local notifications. Notification ids come from a stable hash of the check-in id, so the UI isolate and the background isolate never show duplicates.

## Live map

`LiveMapScreen` (flutter_map + OpenStreetMap tiles) listens to `liveLocations`, which is one small doc per member, and to `places`. It draws geofence circles, accuracy halos, both avatars, and a partner card showing last-seen time, distance and battery. Long-press the map to save a place.
