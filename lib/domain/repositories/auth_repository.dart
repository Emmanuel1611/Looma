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

  /// OAuth sign-in with a Google account. Returns false if the user
  /// cancelled. Creates the Looma profile on first sign-in.
  Future<bool> signInWithGoogle();

  Future<void> signOut();
}
