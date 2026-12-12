/// Single source of truth for Firestore collection names and paths.
/// Keep in sync with firestore.rules and docs/SCHEMA.md.
abstract final class FirestorePaths {
  static const users = 'users';
  static const spaces = 'spaces';
  static const inviteCodes = 'inviteCodes';

  static const places = 'places';
  static const liveLocations = 'liveLocations';
  static const locationHistory = 'locationHistory';
  static const checkIns = 'checkIns';
  static const trips = 'trips';
  static const pauses = 'pauses';

  static String user(String uid) => '$users/$uid';
  static String space(String spaceId) => '$spaces/$spaceId';
  static String invite(String code) => '$inviteCodes/$code';

  static String spacePlaces(String spaceId) => '$spaces/$spaceId/$places';
  static String spaceLiveLocations(String spaceId) => '$spaces/$spaceId/$liveLocations';
  static String spaceHistory(String spaceId) => '$spaces/$spaceId/$locationHistory';
  static String spaceCheckIns(String spaceId) => '$spaces/$spaceId/$checkIns';
  static String spaceTrips(String spaceId) => '$spaces/$spaceId/$trips';
  static String spacePauses(String spaceId) => '$spaces/$spaceId/$pauses';
}
