# Looma

<img src="assets/branding/logo.png" width="96" alt="Looma logo">

Looma does real-time location sharing and accountability for couples, built with Flutter and Firebase.

- **Private couple spaces**: one person creates a single-use 6-digit code (valid 24 h) and the partner enters it. Many couples share one backend, fully isolated from each other.
- **Live map**: both partners on an OpenStreetMap map, with last-seen time, distance and battery level.
- **Background sharing**: an Android foreground service runs a persistent Dart isolate. It reads GPS and battery, adapts accuracy and update rate to the battery level, and writes to Firestore only when you have actually moved.
- **Saved places**: long-press the map to add Home, Work and so on. Arriving at or leaving a place creates an automatic check-in, and the partner gets notified.
- **Check-ins**: manual "I'm here" pings with a note, "please check in" requests, and a partner acknowledgement ("seen ✓").
- **Profile photos**: ⋮ → Profile photo to pick one from your gallery or take a selfie. It shows on the map, the partner card and in Check-ins. Firebase Storage needs the paid plan, so the photo is shrunk to 144 px (about 10–15 KB) and saved on your profile document.
- **Home-screen widget (Android)**: long-press the home screen → Widgets → Looma. It shows your partner's name, the saved place they're at or how far they are from you, their battery and when they were last seen, or that they paused sharing. Looma's background service updates it whenever your partner moves, so it only stays current while your own sharing is on. Tap it to open Looma.
- **Weekly summary**: from History (📈) or the partner card's ⋯ menu. The last 7 days (or up to 3 weeks back) show distance per day (tap a bar to open that day), time at each saved place, and drives with top speed and times over your limit. It reads that week's saved points in one go, so it costs a few hundred to a few thousand Firestore reads each time it opens.
- **Shared trips**: tap ➦ on the partner card and pick a saved place (or your partner) to share where you're heading. Your partner sees a live arrival time on the map and is told when you arrive. The banner shows "running late" if you're 5+ minutes past the ETA. The ETA uses straight-line distance × 1.3 and your recent speed, because routing services cost money; it is an estimate.
- **Quick actions**: on the map's partner card, the ➤ button opens directions to your partner in your maps app, and ⋯ opens one-tap messages ("On my way", "Running late", "Glad you made it ❤️"…), "ask to check in", share a trip and history. Answer your partner's arrival in Check-ins with a ❤️. In Places, the bell on each place turns its arrive/leave notifications off on your phone only. They still show in Check-ins, and safety alerts are never muted.
- **Open pause**: tap the green location icon to pause sharing for 30 minutes, 1 or 2 hours, or until you turn it back on. Nothing is written while paused (no location, history, place alerts or trip updates), and your partner sees "Paused sharing until 6:30 PM" plus a notification. A timed pause ends on its own. Your partner still sees where you were just before the pause.
- **Location history**: pick a day (up to 30 days back) to see your partner's or your own route on the map, with each stop named after the saved place it's in, and the distance travelled. Drives are picked out automatically, with distance, top speed, average speed and any time over a speed you choose (50 to 120 km/h, default 80). Open it from the 🕘 button on the partner card or ⋮ → Location history. Each phone deletes its own points older than 30 days once a day, because Firestore's automatic TTL deletion needs the paid plan.
- **Safety alerts**: hold the red **SOS** button for 2 seconds to send your partner a loud alert with your location, then text or call your emergency contact (set under ⋮ → Emergency contact) or 112. Your partner is also told when your battery drops below 15%, when GPS is turned off, when you stop sharing, and when your phone hasn't sent a location for an hour.

  **Crash detection** (off by default, ⋮ → Crash detection): while you're driving, a hard jolt (4 g or more) followed by the car stopping makes your phone ring with "Were you in a crash?". Tap **I'm OK** within 60 seconds, or your partner gets an SOS with your location. A dropped phone doesn't trigger it, because the car has to have been moving at 25 km/h or more and then stay stopped. The accelerometer is only read while you're driving, so it costs no battery the rest of the day. It can miss a crash or, rarely, go off when nothing happened, so it's a backup, not a replacement for calling for help.

  There's no server on the free Firebase plan, so these alerts are shown by Looma's background service on the partner's phone. If that phone's system kills Looma, alerts arrive the next time the app opens. That's why the SOS screen also offers SMS and a phone call.

![Screens](docs/screenshots/overview.png)

_The screenshots use sample data and a drawn stand-in for the map tiles. Regenerate them with `flutter run -d chrome -t lib/preview/preview_main.dart` and `?screen=map` (or `signin`, `pairing`, `checkins`, `places`, `permissions`, `history`, `week`, `sos`, `trip`, `pause`, `widget`, `crash`)._

| Doc | What's in it |
|---|---|
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Layers, the background pipeline, battery profiles |
| [docs/SCHEMA.md](docs/SCHEMA.md) | Firestore collections and fields |
| [docs/SECURITY_RULES.md](docs/SECURITY_RULES.md) | How each rule protects each feature |
| [firestore.rules](firestore.rules) | The rules themselves |

## Firebase setup

1. Create a Firebase project and enable **Cloud Firestore**. Under **Authentication → Sign-in method**, enable **Email/Password** and **Google**.
   For Google sign-in on Android, add your signing key's SHA-1 and SHA-256 fingerprints under **Project settings → Your apps → Android app**. Get them with `cd android && ./gradlew signingReport` (use the `debug` variant, since release builds are currently signed with the debug key).
2. Generate the config. This overwrites the placeholder `lib/firebase_options.dart` and adds `google-services.json`:
   ```sh
   dart pub global activate flutterfire_cli
   flutterfire configure --project=<project-id> --platforms=android,ios
   ```
3. Deploy the rules and indexes:
   ```sh
   firebase deploy --only firestore:rules,firestore:indexes
   ```

## Run

```sh
flutter pub get
flutter run
```

To test it, sign up on two devices, create a code on one and enter it on the other. Then tap the location icon and allow **"Allow all the time"**.

### Android notes

The full permission list, with the reason for each, is in `android/app/src/main/AndroidManifest.xml`. In short, the app needs FINE/COARSE location, BACKGROUND location, FOREGROUND_SERVICE together with FOREGROUND_SERVICE_LOCATION (Android 14), POST_NOTIFICATIONS (Android 13), BOOT_COMPLETED, and the battery-optimisation exemption. The plugin's `BackgroundService` is redeclared with `foregroundServiceType="location"`. `minSdk` is 24, and core-library desugaring is enabled for `flutter_local_notifications`.

To publish on Google Play you'll need the background-location declaration form and a short video of the in-app disclosure (`PermissionsScreen`).

### iOS notes

`Info.plist` has the location usage strings and `UIBackgroundModes: location, fetch`. Before shipping on iOS, add the `permission_handler` Podfile macros (`PERMISSION_LOCATION=1`, `PERMISSION_NOTIFICATIONS=1`).

## Tests

```sh
flutter test                      # domain logic, tracker, pairing transaction (87 tests)
cd test/rules && npm i && npm test  # security rules on the Firestore emulator (22 tests, needs Java)
```
