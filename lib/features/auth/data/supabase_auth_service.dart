import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../services/supabase_client.dart';
import '../../../services/notifications.dart';
import '../../../data/local_ledger.dart';
import '../domain/auth_service.dart';

class SupabaseAuthService implements EmailCodeAuth {
  SupabaseAuthService(this._client, this._google, this._ledger);
  final LocalLedger _ledger;
  final Future<SupabaseClient> _client;
  final GoogleSignIn _google;
  String? _pendingEmail;

  // GoogleSignIn.initialize must run only once per app process.
  late final String _googleNonce = Supabase.instance.client.auth
      .generateRawNonce();
  late final Future<void> _googleReady = _google.initialize(
    serverClientId: '1006077714306-f4idv7r4of6v04cnrujv5emorvjinq5f.apps.googleusercontent.com',
    nonce: _hash(_googleNonce),
  );

  static String _hash(String nonce) =>
      sha256.convert(utf8.encode(nonce)).toString();
  static SignInMethod _method(User u) {
    if (u.identities?.any((i) => i.provider == 'apple') == true) {
      return SignInMethod.apple;
    }
    return switch (u.appMetadata['provider']) {
      'google' => SignInMethod.google,
      'apple' => SignInMethod.apple,
      _ => SignInMethod.email,
    };
  }

  @override
  Stream<AppUser?> get user async* {
    final auth = (await _client).auth;
    AppUser? current() {
      final u = auth.currentUser;
      if (u == null) return null;
      return (
        id: u.id,
        email: u.email,
        method: _method(u),
        verified:
            u.emailConfirmedAt != null ||
            (u.email == null && _method(u) == SignInMethod.apple),
      );
    }

    yield current();
    yield* auth.onAuthStateChange
        .handleError(
          (Object error) {},
          test: (e) => e is AuthRetryableFetchException,
        )
        .map((_) => current())
        .distinct();
  }

  Future<void> _run(Future<void> Function(SupabaseClient client) action) async {
    try {
      await action(await _client);
    } on AuthFailure {
      rethrow;
    } on GoogleSignInException catch (e) {
      throw e.code == GoogleSignInExceptionCode.canceled
          ? AuthFailure.cancelled
          : AuthFailure.unavailable;
    } on SignInWithAppleAuthorizationException catch (e) {
      throw e.code == AuthorizationErrorCode.canceled
          ? AuthFailure.cancelled
          : AuthFailure.unavailable;
    } on AuthRetryableFetchException {
      throw AuthFailure.network;
    } on AuthException catch (e) {
      if (e.statusCode == '429') throw AuthFailure.tooManyAttempts;
      throw authFailureFromCode(e.code);
    } on SocketException {
      throw AuthFailure.network;
    } on TimeoutException {
      throw AuthFailure.network;
    } catch (_) {
      throw AuthFailure.unknown;
    }
  }

  @override
  Future<void> createAccount(String email, String password) => _run((c) async {
    if (!isValidNewPassword(password, requireDigit: true)) {
      throw AuthFailure.weakPassword;
    }
    final response = await c.auth.signUp(email: email, password: password);
    _pendingEmail = response.session == null ? email : null;
  });

  @override
  Future<void> signInWithEmail(String email, String password) =>
      _run((c) async {
        try {
          await c.auth.signInWithPassword(email: email, password: password);
          _pendingEmail = null;
        } on AuthException catch (e) {
          if (e.code == 'email_not_confirmed') _pendingEmail = email;
          rethrow;
        }
      });

  @override
  Future<void> sendVerification() => _run((c) async {
    final email = _pendingEmail ?? c.auth.currentUser?.email;
    if (email == null) throw AuthFailure.invalidEmail;
    await c.auth.resend(type: OtpType.signup, email: email);
  });

  @override
  Future<void> confirmEmail(String email, String code) => _run((c) async {
    await c.auth.verifyOTP(email: email, token: code, type: OtpType.signup);
    _pendingEmail = null;
  });

  @override
  Future<void> sendPasswordReset(String email) => _run((c) async {
    try {
      await c.auth.resetPasswordForEmail(email);
    } on AuthException catch (e) {
      if (e.code != 'user_not_found') rethrow;
    }
  });

  Future<void> _isolated(Future<void> Function(SupabaseClient) action) async {
    final temp = isolatedAuthClient();
    try {
      await action(temp);
    } finally {
      if (temp.auth.currentSession != null) {
        try {
          await temp.auth.signOut(scope: SignOutScope.local);
        } on Exception {
          /* No persistent storage. */
        }
      }
      await temp.dispose();
    }
  }

  @override
  Future<void> recoverPassword(String email, String code, String password) =>
      _run(
        (_) => _isolated((c) async {
          if (!isValidNewPassword(password, requireDigit: true)) {
            throw AuthFailure.weakPassword;
          }
          await c.auth.verifyOTP(
            email: email,
            token: code,
            type: OtpType.recovery,
          );
          await c.auth.updateUser(UserAttributes(password: password));
          await c.auth.signOut(scope: SignOutScope.global);
        }),
      );

  Future<void> _loginGoogle(SupabaseClient c) async {
    await _googleReady;
    const scopes = ['email', 'profile'];
    final account = await _google.authenticate(scopeHint: scopes);
    final token = account.authentication.idToken;
    if (token == null) throw AuthFailure.unavailable;
    final authorization = await account.authorizationClient
        .authorizationForScopes(scopes);
    await c.auth.signInWithIdToken(
      provider: OAuthProvider.google,
      accessToken: authorization?.accessToken,
      idToken: token,
      nonce: _googleNonce,
    );
  }

  Future<String> _loginApple(SupabaseClient c) async {
    final nonce = c.auth.generateRawNonce();
    final credential = await SignInWithApple.getAppleIDCredential(
      scopes: [AppleIDAuthorizationScopes.email],
      nonce: _hash(nonce),
    );
    final token = credential.identityToken;
    if (token == null) throw AuthFailure.unavailable;
    await c.auth.signInWithIdToken(
      provider: OAuthProvider.apple,
      idToken: token,
      nonce: nonce,
    );
    return credential.authorizationCode;
  }

  @override
  Future<void> signInWithGoogle() => _run(_loginGoogle);
  @override
  Future<void> signInWithApple() => _run((c) async {
    await _loginApple(c);
  });

  @override
  Future<void> refreshSession() => _run((c) async {
    final session = c.auth.currentSession;
    if (session == null) return;
    if (session.isExpired) await c.auth.refreshSession();
    try {
      await c.auth.getUser();
    } on AuthException catch (e) {
      if (c.auth.currentUser?.id == session.user.id &&
          const {
            'user_banned',
            'user_not_found',
            'session_not_found',
            'bad_jwt',
          }.contains(e.code)) {
        await c.auth.signOut(scope: SignOutScope.local);
        return;
      }
      rethrow;
    }
  });

  @override
  Future<void> signOut() => _run((c) async {
    _pendingEmail = null;
    final uid = c.auth.currentUser?.id;
    final google = c.auth.currentUser?.appMetadata['provider'] == 'google';
    if (!localIntegration) {
      await Alerts.unregister().timeout(
        const Duration(seconds: 5),
        onTimeout: () {},
      );
    }
    await c.auth.signOut(scope: SignOutScope.local);
    if (uid != null) {
      final account = _ledger.account(uid);
      if (!await account.hasPending()) await account.forget();
    }
    if (google) {
      try {
        await _googleReady;
        await _google.signOut();
      } on Exception {
        /* Local session is already cleared. */
      }
    }
  });

  @override
  Future<void> deleteAccount({String? password}) => _run((c) async {
    final original = c.auth.currentUser;
    if (original == null) throw AuthFailure.invalidCredentials;
    await _isolated((fresh) async {
      String? code;
      switch (_method(original)) {
        case SignInMethod.email:
          await fresh.auth.signInWithPassword(
            email: original.email!,
            password: password ?? '',
          );
        case SignInMethod.google:
          await _loginGoogle(fresh);
        case SignInMethod.apple:
          code = await _loginApple(fresh);
      }
      if (fresh.auth.currentUser?.id != original.id ||
          c.auth.currentUser?.id != original.id) {
        throw AuthFailure.invalidCredentials;
      }
      try {
        final response = await fresh.functions.invoke(
          'delete-account',
          body: {'appleCode': code},
        );
        if (response.data['deleted'] != true) {
          throw AuthFailure.cleanupUnavailable;
        }
      } on FunctionException catch (e) {
        if (e.status == 422) throw AuthFailure.appleRevocation;
        throw AuthFailure.cleanupUnavailable;
      }
    });
    try {
      await _ledger.account(original.id).forget();
      await _ledger.account(original.id).setAlertPreferences(null);
    } finally {
      await signOut();
    }
  });
}

AuthFailure authFailureFromCode(String? code) => switch (code) {
  'invalid_credentials' ||
  'user_not_found' ||
  'invalid_grant' => AuthFailure.invalidCredentials,
  'email_not_confirmed' => AuthFailure.unverified,
  'email_address_invalid' ||
  'validation_failed' => AuthFailure.invalidEmail,
  'email_exists' || 'user_already_exists' => AuthFailure.emailInUse,
  'weak_password' => AuthFailure.weakPassword,
  'same_password' => AuthFailure.unchangedPassword,
  'otp_expired' || 'otp_disabled' => AuthFailure.invalidCode,
  'over_request_rate_limit' ||
  'over_email_send_rate_limit' => AuthFailure.tooManyAttempts,
  'user_banned' => AuthFailure.disabled,
  'provider_disabled' ||
  'signup_disabled' ||
  'email_provider_disabled' ||
  'unexpected_failure' => AuthFailure.unavailable,
  _ => AuthFailure.unknown,
};
