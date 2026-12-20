import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../domain/auth_service.dart';

class FirebaseAuthService implements AuthService {
  FirebaseAuthService(this._auth, this._google, {required this.requestCleanup});

  final FirebaseAuth _auth;
  final GoogleSignIn _google;

  final Future<void> Function(String uid) requestCleanup;

  // The plugin must be initialized exactly once, before any other call.
  late final Future<void> _googleReady = _google.initialize();

  @override
  Stream<AppUser?> get user => _auth.userChanges().map(
    (user) => user == null
        ? null
        : (
            id: user.uid,
            email: user.email,
            method: _methodOf(user),
            verified: user.emailVerified ||
                (user.email == null && _methodOf(user) == SignInMethod.apple),
          ),
  ).distinct();

  @override
  Future<void> signInWithEmail(String email, String password) => _guard(
    () => _auth.signInWithEmailAndPassword(email: email, password: password),
  );

  @override
  Future<void> createAccount(String email, String password) => _guard(() async {
    if (!isValidNewPassword(password)) {
      throw AuthFailure.weakPassword;
    }
    final result = await _auth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
    await _auth.setLanguageCode('ar');
    await result.user!.sendEmailVerification();
  });

  @override
  Future<void> sendVerification() => _guard(() async {
    final user = _auth.currentUser;
    if (user == null) throw AuthFailure.invalidCredentials;
    await _auth.setLanguageCode('ar');
    await user.sendEmailVerification();
  });

  @override
  Future<void> refreshSession() => _guard(() async {
    final current = _auth.currentUser;
    if (current == null) return;
    try {
      await current.getIdToken(true);
      if (_auth.currentUser?.uid == current.uid) await current.reload();
    } on FirebaseAuthException catch (e) {
      if (const {'user-disabled', 'user-not-found', 'user-token-expired',
          'invalid-user-token'}.contains(e.code) &&
          _auth.currentUser?.uid == current.uid) {
        await _auth.signOut();
        return;
      }
      rethrow;
    }
  });

  @override
  Future<void> sendPasswordReset(String email) => _guard(() async {
    await _auth.setLanguageCode('ar');
    try {
      await _auth.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (e) {
      if (e.code != 'user-not-found') rethrow;
    }
  });

  @override
  Future<void> signInWithGoogle() =>
      _guard(() async => _auth.signInWithCredential(await _googleCredential()));

  @override
  Future<void> signInWithApple() =>
      _guard(() => _auth.signInWithProvider(_appleProvider));

  @override
  Future<void> signOut() => _guard(() async {
    final user = _auth.currentUser;
    await _auth.signOut();
    if (user != null && _methodOf(user) == SignInMethod.google) {
      await _googleReady;
      await _google.signOut();
    }
  });

  @override
  Future<void> deleteAccount({String? password}) => _guard(() async {
    final user = _auth.currentUser;
    if (user == null) throw AuthFailure.invalidCredentials;
    String? appleCode;
    switch (_methodOf(user)) {
      case SignInMethod.email:
        await user.reauthenticateWithCredential(
          EmailAuthProvider.credential(
            email: user.email ?? (throw AuthFailure.invalidCredentials),
            password: password ?? '',
          ),
        );
      case SignInMethod.google:
        await user.reauthenticateWithCredential(await _googleCredential());
      case SignInMethod.apple:
        final result = await user.reauthenticateWithProvider(_appleProvider);
        // Apple requires its token to be revoked when an account is deleted.
        appleCode = result.additionalUserInfo?.authorizationCode;
        if (appleCode == null || appleCode.isEmpty) {
          throw AuthFailure.appleRevocation;
        }
    }
    if (_auth.currentUser?.uid != user.uid) {
      throw AuthFailure.invalidCredentials;
    }
    await user.getIdToken(true);
    try {
      await requestCleanup(user.uid);
    } on Exception {
      throw AuthFailure.cleanupUnavailable;
    }
    if (_auth.currentUser?.uid != user.uid) {
      throw AuthFailure.invalidCredentials;
    }
    try {
      if (appleCode != null) {
        await _auth.revokeTokenWithAuthorizationCode(appleCode);
      }
      // A queued request alone never authorizes the worker to detach anyone.
      await user.delete();
    } on Exception {
      // The request invalidates older Firestore sessions. A surviving
      // account can refresh its token without losing its membership.
      if (_auth.currentUser?.uid == user.uid) {
        await Future<void>.delayed(const Duration(seconds: 1));
        await user.getIdToken(true).onError((_, _) => null);
      }
      rethrow;
    }
  });

  AppleAuthProvider get _appleProvider =>
      AppleAuthProvider()..addScope('email');

  Future<OAuthCredential> _googleCredential() async {
    await _googleReady;
    final account = await _google.authenticate();
    return GoogleAuthProvider.credential(
      idToken: account.authentication.idToken,
    );
  }

  static SignInMethod _methodOf(User user) {
    final ids = user.providerData.map((info) => info.providerId);
    if (ids.contains('apple.com')) return SignInMethod.apple;
    if (ids.contains('google.com')) return SignInMethod.google;
    return SignInMethod.email;
  }

  static Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on AuthFailure {
      rethrow;
    } on FirebaseAuthException catch (e) {
      throw authFailureFromCode(e.code);
    } on GoogleSignInException catch (e) {
      throw switch (e.code) {
        GoogleSignInExceptionCode.canceled => AuthFailure.cancelled,
        GoogleSignInExceptionCode.clientConfigurationError ||
        GoogleSignInExceptionCode.providerConfigurationError =>
          AuthFailure.unavailable,
        _ => AuthFailure.unknown,
      };
    } catch (_) {
      throw AuthFailure.unknown;
    }
  }
}

AuthFailure authFailureFromCode(String code) => switch (code) {
  'canceled' || 'web-context-canceled' => AuthFailure.cancelled,
  'invalid-credential' ||
  'wrong-password' ||
  'missing-password' ||
  'user-not-found' ||
  'user-mismatch' => AuthFailure.invalidCredentials,
  'invalid-email' => AuthFailure.invalidEmail,
  'email-already-in-use' ||
  'account-exists-with-different-credential' => AuthFailure.emailInUse,
  'weak-password' => AuthFailure.weakPassword,
  'network-request-failed' => AuthFailure.network,
  'too-many-requests' => AuthFailure.tooManyAttempts,
  'user-disabled' => AuthFailure.disabled,
  'operation-not-allowed' => AuthFailure.unavailable,
  _ => AuthFailure.unknown,
};
