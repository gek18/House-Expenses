import 'dart:developer';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../domain/auth_service.dart';

class FirebaseAuthService implements AuthService {
  FirebaseAuthService(this._auth, this._google, {required this.deleteUserData});

  final FirebaseAuth _auth;
  final GoogleSignIn _google;

  /// Deletes what the other features store about a user.
  final Future<void> Function(String userId) deleteUserData;

  // The plugin must be initialized exactly once, before any other call.
  late final Future<void> _googleReady = _google.initialize();

  @override
  Stream<AppUser?> get user => _auth.authStateChanges().map(
    (user) => user == null
        ? null
        : (id: user.uid, email: user.email, method: _methodOf(user)),
  );

  @override
  Future<void> signInWithEmail(String email, String password) => _guard(
    () => _auth.signInWithEmailAndPassword(email: email, password: password),
  );

  @override
  Future<void> createAccount(String email, String password) => _guard(
    () =>
        _auth.createUserWithEmailAndPassword(email: email, password: password),
  );

  @override
  Future<void> sendPasswordReset(String email) => _guard(() async {
    await _auth.setLanguageCode('ar');
    await _auth.sendPasswordResetEmail(email: email);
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
    final user = _auth.currentUser!;
    switch (_methodOf(user)) {
      case SignInMethod.email:
        await user.reauthenticateWithCredential(
          EmailAuthProvider.credential(
            email: user.email!,
            password: password ?? '',
          ),
        );
      case SignInMethod.google:
        await user.reauthenticateWithCredential(await _googleCredential());
      case SignInMethod.apple:
        final result = await user.reauthenticateWithProvider(_appleProvider);
        // Apple requires its token to be revoked when an account is deleted.
        final code = result.additionalUserInfo?.authorizationCode;
        if (code != null) await _auth.revokeTokenWithAuthorizationCode(code);
    }
    // Must come first: the database refuses a user who no longer exists.
    await deleteUserData(user.uid);
    await user.delete();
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
    } on FirebaseAuthException catch (e, stack) {
      throw _report(authFailureFromCode(e.code), e, stack);
    } on GoogleSignInException catch (e, stack) {
      throw _report(
        switch (e.code) {
          GoogleSignInExceptionCode.canceled => AuthFailure.cancelled,
          GoogleSignInExceptionCode.clientConfigurationError ||
          GoogleSignInExceptionCode.providerConfigurationError =>
            AuthFailure.unavailable,
          _ => AuthFailure.unknown,
        },
        e,
        stack,
      );
    } catch (e, stack) {
      throw _report(AuthFailure.unknown, e, stack);
    }
  }

  static AuthFailure _report(AuthFailure failure, Object e, StackTrace stack) {
    log('auth: ${failure.name}', error: e, stackTrace: stack);
    return failure;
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
