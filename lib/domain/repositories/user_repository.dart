import '../entities/app_user.dart';

abstract interface class UserRepository {
  /// Own profile or partner profile. Rules deny anyone else.
  Stream<AppUser?> watchUser(String uid);
  Future<void> createProfile(AppUser user);
}
