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
  Future<void> signOut() => _auth.signOut();

  Future<void> _guard(Future<void> Function() body) async {
    try {
      await body();
    } on FirebaseAuthException catch (e) {
      throw LoomaFailure(e.message ?? 'Authentication failed', code: e.code);
    }
  }
}
