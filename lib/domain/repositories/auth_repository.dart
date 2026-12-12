abstract interface class AuthRepository {
  /// Emits the signed-in uid, or null when signed out.
  Stream<String?> authStateChanges();
  String? get currentUid;

  Future<void> signIn({required String email, required String password});
  Future<void> register({
    required String email,
    required String password,
    required String displayName,
  });
  Future<void> signOut();
}
