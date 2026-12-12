import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/entities/app_user.dart';
import '../../domain/entities/check_in.dart';
import '../../domain/entities/location_sample.dart';
import '../../domain/entities/saved_place.dart';
import '../../domain/entities/sharing_pause.dart';
import '../../domain/entities/space.dart';
import '../../domain/entities/trip.dart';

typedef Json = Map<String, dynamic>;

DateTime? _date(Object? v) => v is Timestamp ? v.toDate() : null;
double? _double(Object? v) => v is num ? v.toDouble() : null;

AppUser userFromDoc(DocumentSnapshot<Json> doc) {
  final d = doc.data()!;
  return AppUser(
    uid: doc.id,
    displayName: d['displayName'] as String? ?? '',
    email: d['email'] as String?,
    photoUrl: d['photoUrl'] as String?,
    photoData: d['photoData'] as String?,
    spaceId: d['spaceId'] as String?,
  );
}

Space spaceFromDoc(DocumentSnapshot<Json> doc) {
  final d = doc.data()!;
  return Space(
    id: doc.id,
    memberIds: List<String>.from(d['memberIds'] as List? ?? const []),
    createdBy: d['createdBy'] as String,
    status: SpaceStatus.values.asNameMap()[d['status']] ?? SpaceStatus.ended,
    inviteCode: d['inviteCode'] as String?,
    inviteExpiresAt: _date(d['inviteExpiresAt']),
    pairedAt: _date(d['pairedAt']),
  );
}

SavedPlace placeFromDoc(DocumentSnapshot<Json> doc) {
  final d = doc.data()!;
  return SavedPlace(
    id: doc.id,
    name: d['name'] as String,
    lat: _double(d['lat'])!,
    lng: _double(d['lng'])!,
    radiusMeters: _double(d['radiusMeters'])!,
    createdBy: d['createdBy'] as String,
  );
}

LiveLocation liveLocationFromDoc(DocumentSnapshot<Json> doc) {
  final d = doc.data()!;
  return LiveLocation(
    uid: doc.id,
    lat: _double(d['lat'])!,
    lng: _double(d['lng'])!,
    accuracy: _double(d['accuracy']),
    speed: _double(d['speed']),
    batteryLevel: (d['batteryLevel'] as num?)?.toInt(),
    isCharging: d['isCharging'] as bool? ?? false,
    profile: d['profile'] as String?,
    updatedAt: _date(d['updatedAt']),
  );
}

LocationSample historyFromDoc(DocumentSnapshot<Json> doc) {
  final d = doc.data()!;
  return LocationSample(
    lat: _double(d['lat'])!,
    lng: _double(d['lng'])!,
    recordedAt: _date(d['recordedAt']) ?? DateTime.now(),
    accuracy: _double(d['accuracy']),
    speed: _double(d['speed']),
    batteryLevel: (d['batteryLevel'] as num?)?.toInt(),
  );
}

CheckIn checkInFromDoc(DocumentSnapshot<Json> doc) {
  final d = doc.data()!;
  return CheckIn(
    id: doc.id,
    uid: d['uid'] as String,
    type: CheckInType.values.asNameMap()[d['type']] ?? CheckInType.manual,
    message: d['message'] as String?,
    placeId: d['placeId'] as String?,
    placeName: d['placeName'] as String?,
    lat: _double(d['lat']),
    lng: _double(d['lng']),
    batteryLevel: (d['batteryLevel'] as num?)?.toInt(),
    // Pending server timestamps read as null locally; fall back to now so
    // the item sorts at the top until the server confirms it.
    createdAt: _date(d['createdAt']) ?? DateTime.now(),
    acknowledgedAt: _date(d['acknowledgedAt']),
    acknowledgedBy: d['acknowledgedBy'] as String?,
  );
}

Trip tripFromDoc(DocumentSnapshot<Json> doc) {
  final d = doc.data()!;
  return Trip(
    uid: doc.id,
    destName: d['destName'] as String? ?? '',
    destLat: _double(d['destLat'])!,
    destLng: _double(d['destLng'])!,
    arriveRadius: _double(d['arriveRadius']) ?? 150,
    status: TripStatus.values.asNameMap()[d['status']] ?? TripStatus.cancelled,
    destPlaceId: d['destPlaceId'] as String?,
    startedAt: _date(d['startedAt']),
    etaAt: _date(d['etaAt']),
    remainingMeters: _double(d['remainingMeters']),
    updatedAt: _date(d['updatedAt']),
    endedAt: _date(d['endedAt']),
  );
}

SharingPause pauseFromDoc(DocumentSnapshot<Json> doc) {
  final d = doc.data()!;
  return SharingPause(uid: doc.id, pausedAt: _date(d['pausedAt']), until: _date(d['until']));
}
