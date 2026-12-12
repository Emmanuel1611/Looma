/// A Looma account. Stored at `users/{uid}`.
class AppUser {
  const AppUser({
    required this.uid,
    required this.displayName,
    this.email,
    this.photoUrl,
    this.spaceId,
  });

  final String uid;
  final String displayName;
  final String? email;
  final String? photoUrl;

  /// The couple space this user belongs to, or null when unpaired.
  final String? spaceId;
}
