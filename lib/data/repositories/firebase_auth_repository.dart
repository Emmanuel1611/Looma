import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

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
    try {
      final cred = await _signInWithGoogle();
      if (cred == null) return false;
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

  /// Android: the native Google account picker returns an ID token that
  /// Firebase exchanges for a session. The browser-redirect flow is avoided
  /// there because Chrome's storage partitioning breaks it ("missing initial
  /// state"). Elsewhere the Firebase popup flow is used.
  Future<UserCredential?> _signInWithGoogle() async {
    final google = GoogleSignIn.instance;
    if (!_useNativeGoogle) {
      final provider = GoogleAuthProvider()
        ..addScope('email')
        ..setCustomParameters({'prompt': 'select_account'});
      return _auth.signInWithProvider(provider);
    }
    try {
      // The web client ID comes from google-services.json
      // (default_web_client_id), so nothing is hard-coded here.
      await (_googleInit ??= google.initialize());
      final account = await google.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) {
        throw const LoomaFailure('Google did not return an ID token', code: 'no-id-token');
      }
      return await _auth.signInWithCredential(GoogleAuthProvider.credential(idToken: idToken));
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted) {
        return null;
      }
      throw LoomaFailure(_googleMessage(e), code: 'google-${e.code.name}');
    }
  }

  static Future<void>? _googleInit;

  // iOS would also need a GIDClientID and URL scheme in Info.plist, so the
  // native picker is used on Android only for now.
  static bool get _useNativeGoogle => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static String _googleMessage(GoogleSignInException e) => switch (e.code) {
    GoogleSignInExceptionCode.clientConfigurationError ||
    GoogleSignInExceptionCode.providerConfigurationError =>
      'Google sign-in is not set up for this build. Check the SHA fingerprints in Firebase.',
    _ => e.description ?? 'Google sign-in failed',
  };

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
  Future<void> signOut() async {
    if (_useNativeGoogle && _googleInit != null) {
      // Forget the chosen account so the picker shows again next time.
      await GoogleSignIn.instance.signOut().catchError((_) {});
    }
    await _auth.signOut();
  }

  Future<void> _guard(Future<void> Function() body) async {
    try {
      await body();
    } on FirebaseAuthException catch (e) {
      throw LoomaFailure(e.message ?? 'Authentication failed', code: e.code);
    }
  }
}
