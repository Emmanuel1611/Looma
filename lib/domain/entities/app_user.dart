/// A Looma account. Stored at `users/{uid}`.
class AppUser {
  const AppUser({
    required this.uid,
    required this.displayName,
    this.email,
    this.photoUrl,
    this.photoData,
    this.spaceId,
  });

  final String uid;
  final String displayName;
  final String? email;
  final String? photoUrl;

  /// A small profile photo the user picked in Looma: base64 of a JPEG of
  /// about 160 px. Stored on the profile itself because Firebase Storage
  /// needs the paid plan. Wins over [photoUrl] when both are set.
  final String? photoData;

  /// The couple space this user belongs to, or null when unpaired.
  final String? spaceId;
}
