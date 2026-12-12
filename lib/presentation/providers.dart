import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repositories/firebase_auth_repository.dart';
import '../data/repositories/firestore_check_in_repository.dart';
import '../data/repositories/firestore_location_repository.dart';
import '../data/repositories/firestore_pause_repository.dart';
import '../data/repositories/firestore_place_repository.dart';
import '../data/repositories/firestore_space_repository.dart';
import '../data/repositories/firestore_trip_repository.dart';
import '../data/repositories/firestore_user_repository.dart';
import '../domain/entities/app_user.dart';
import '../domain/entities/check_in.dart';
import '../domain/entities/location_sample.dart';
import '../domain/entities/saved_place.dart';
import '../domain/entities/sharing_pause.dart';
import '../domain/entities/space.dart';
import '../domain/entities/trip.dart';
import '../domain/repositories/auth_repository.dart';
import '../domain/repositories/check_in_repository.dart';
import '../domain/repositories/location_repository.dart';
import '../domain/repositories/pause_repository.dart';
import '../domain/repositories/place_repository.dart';
import '../domain/repositories/space_repository.dart';
import '../domain/repositories/trip_repository.dart';
import '../domain/repositories/user_repository.dart';
import '../services/background_location_service.dart';
import '../services/location_tracker.dart';
import '../services/notification_service.dart';
import '../services/permission_service.dart';
import '../services/platform_sources.dart';

// ---------------------------------------------------------------- infra

final firestoreProvider = Provider<FirebaseFirestore>((_) => FirebaseFirestore.instance);
final firebaseAuthProvider = Provider<FirebaseAuth>((_) => FirebaseAuth.instance);

final notificationServiceProvider = Provider<NotificationService>((_) => NotificationService());
final backgroundServiceProvider = Provider<BackgroundLocationService>(
  (_) => BackgroundLocationService(),
);
final permissionServiceProvider = Provider((_) => const PermissionService());
final positionSourceProvider = Provider<PositionSource>((_) => const GeolocatorPositionSource());
final batterySourceProvider = Provider<BatterySource>((_) => BatteryPlusSource());

// ---------------------------------------------------------- repositories

final userRepositoryProvider = Provider<UserRepository>(
  (ref) => FirestoreUserRepository(ref.watch(firestoreProvider)),
);
final authRepositoryProvider = Provider<AuthRepository>(
  (ref) =>
      FirebaseAuthRepository(ref.watch(firebaseAuthProvider), ref.watch(userRepositoryProvider)),
);
final spaceRepositoryProvider = Provider<SpaceRepository>(
  (ref) => FirestoreSpaceRepository(ref.watch(firestoreProvider)),
);
final placeRepositoryProvider = Provider<PlaceRepository>(
  (ref) => FirestorePlaceRepository(ref.watch(firestoreProvider)),
);
final locationRepositoryProvider = Provider<LocationRepository>(
  (ref) => FirestoreLocationRepository(ref.watch(firestoreProvider)),
);
final checkInRepositoryProvider = Provider<CheckInRepository>(
  (ref) => FirestoreCheckInRepository(ref.watch(firestoreProvider)),
);

final tripRepositoryProvider = Provider<TripRepository>(
  (ref) => FirestoreTripRepository(ref.watch(firestoreProvider)),
);

final pauseRepositoryProvider = Provider<PauseRepository>(
  (ref) => FirestorePauseRepository(ref.watch(firestoreProvider)),
);

// ----------------------------------------------------------------- state

final authUidProvider = StreamProvider<String?>(
  (ref) => ref.watch(authRepositoryProvider).authStateChanges(),
);

final currentUserProvider = StreamProvider<AppUser?>((ref) {
  final uid = ref.watch(authUidProvider).value;
  if (uid == null) return Stream.value(null);
  return ref.watch(userRepositoryProvider).watchUser(uid);
});

final spaceProvider = StreamProvider<Space?>((ref) {
  final spaceId = ref.watch(currentUserProvider.select((u) => u.value?.spaceId));
  if (spaceId == null) return Stream.value(null);
  return ref.watch(spaceRepositoryProvider).watchSpace(spaceId);
});

/// The partner's profile — readable only because the rules allow members of
/// the same space to read each other's `users` doc.
final partnerProvider = StreamProvider<AppUser?>((ref) {
  final uid = ref.watch(authUidProvider).value;
  final space = ref.watch(spaceProvider).value;
  final partnerId = (uid == null || space == null) ? null : space.partnerOf(uid);
  if (partnerId == null) return Stream.value(null);
  return ref.watch(userRepositoryProvider).watchUser(partnerId);
});

String? _activeSpaceId(Ref ref) {
  final space = ref.watch(spaceProvider).value;
  return (space != null && space.isActive) ? space.id : null;
}

final placesProvider = StreamProvider<List<SavedPlace>>((ref) {
  final id = _activeSpaceId(ref);
  if (id == null) return Stream.value(const []);
  return ref.watch(placeRepositoryProvider).watchPlaces(id);
});

final liveLocationsProvider = StreamProvider<List<LiveLocation>>((ref) {
  final id = _activeSpaceId(ref);
  if (id == null) return Stream.value(const []);
  return ref.watch(locationRepositoryProvider).watchLiveLocations(id);
});

final checkInsProvider = StreamProvider<List<CheckIn>>((ref) {
  final id = _activeSpaceId(ref);
  if (id == null) return Stream.value(const []);
  return ref.watch(checkInRepositoryProvider).watchCheckIns(id);
});

/// Both members' trip docs (active or finished).
final tripsProvider = StreamProvider<List<Trip>>((ref) {
  final id = _activeSpaceId(ref);
  if (id == null) return Stream.value(const []);
  return ref.watch(tripRepositoryProvider).watchTrips(id);
});

/// Both members' pauses. A doc whose time has run out is ignored by the UI.
final pausesProvider = StreamProvider<List<SharingPause>>((ref) {
  final id = _activeSpaceId(ref);
  if (id == null) return Stream.value(const []);
  return ref.watch(pauseRepositoryProvider).watchPauses(id);
});

final trackerStatusProvider = StreamProvider<TrackerStatus?>(
  (ref) => ref.watch(backgroundServiceProvider).statusUpdates(),
);

/// Base map layer. Overridable so previews/tests don't need network tiles.
final mapBaseLayerProvider = Provider<Widget>(
  (_) => TileLayer(
    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    userAgentPackageName: 'com.looma.looma',
  ),
);
