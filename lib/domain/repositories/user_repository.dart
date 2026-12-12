import '../entities/app_user.dart';

abstract interface class UserRepository {
  /// Own profile or partner profile. Rules deny anyone else.
  Stream<AppUser?> watchUser(String uid);
  Future<void> createProfile(AppUser user);

  /// Creates the profile only if `users/{uid}` doesn't exist yet. Used after
  /// OAuth sign-in, where the first sign-in is also the sign-up.
  Future<void> ensureProfile(AppUser user);

  /// Sets (or with null, removes) the caller's own profile photo, as the
  /// base64 JPEG described on [AppUser.photoData].
  Future<void> setPhoto(String uid, String? photoData);
}
