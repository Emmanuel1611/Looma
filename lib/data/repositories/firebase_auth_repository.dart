import 'package:firebase_auth/firebase_auth.dart';

import '../../core/failures.dart';
import '../../domain/entities/app_user.dart';
import '../../domain/repositories/auth_repository.dart';
import '../../domain/repositories/user_repository.dart';

class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository(this._auth, this._users);

  final FirebaseAuth _auth;
  final UserRepository _users;

  @override
  Stream<String?> authStateChanges() => _auth.authStateChanges().map((u) => u?.uid);

  @override
  String? get currentUid => _auth.currentUser?.uid;

  @override
  Future<void> signIn({required String email, required String password}) =>
      _guard(() => _auth.signInWithEmailAndPassword(email: email.trim(), password: password));

  @override
  Future<void> register({
    required String email,
    required String password,
    required String displayName,
  }) => _guard(() async {
    final cred = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = cred.user!;
    await user.updateDisplayName(displayName.trim());
    await _users.createProfile(
      AppUser(uid: user.uid, displayName: displayName.trim(), email: user.email),
    );
  });

  @override
  Future<bool> signInWithGoogle() async {
    final provider = GoogleAuthProvider()
      ..addScope('email')
      ..setCustomParameters({'prompt': 'select_account'});
    try {
      // Firebase runs the OAuth flow in a secure browser tab and exchanges
      // the result for a Firebase session; no client secrets in the app.
      final cred = await _auth.signInWithProvider(provider);
      final user = cred.user!;
      await _users.ensureProfile(
        AppUser(
          uid: user.uid,
          displayName: profileName(user.displayName, user.email),
          email: user.email,
          photoUrl: user.photoURL,
        ),
      );
      return true;
    } on FirebaseAuthException catch (e) {
      if (_cancelCodes.contains(e.code)) return false;
      throw LoomaFailure(e.message ?? 'Google sign-in failed', code: e.code);
    }
  }

  static const _cancelCodes = {'web-context-canceled', 'canceled', 'popup-closed-by-user'};

  /// Display name for a new profile: the account name, else the email's
  /// local part, trimmed to the 50 characters the security rules allow.
  static String profileName(String? displayName, String? email) {
    var name = displayName?.trim() ?? '';
    if (name.isEmpty) name = (email ?? '').split('@').first.trim();
    if (name.isEmpty) name = 'Looma user';
    return name.length > 50 ? name.substring(0, 50) : name;
  }

  @override
  Future<void> signOut() => _auth.signOut();

  Future<void> _guard(Future<void> Function() body) async {
    try {
      await body();
    } on FirebaseAuthException catch (e) {
      throw LoomaFailure(e.message ?? 'Authentication failed', code: e.code);
    }
  }
}
