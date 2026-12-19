enum SignInMethod { email, google, apple }

typedef AppUser = ({String id, String? email, SignInMethod method});

/// Why an [AuthService] call failed. Every method throws only this.
enum AuthFailure implements Exception {
  cancelled,
  invalidCredentials,
  invalidEmail,
  emailInUse,
  weakPassword,
  network,
  tooManyAttempts,
  disabled,
  unavailable,
  unknown,
}

abstract interface class AuthService {
  /// The signed-in user, or null. Emits on every sign-in and sign-out.
  Stream<AppUser?> get user;

  Future<void> signInWithEmail(String email, String password);
  Future<void> createAccount(String email, String password);
  Future<void> sendPasswordReset(String email);
  Future<void> signInWithGoogle();
  Future<void> signInWithApple();
  Future<void> signOut();

  /// Confirms the user's identity again, then deletes the account for good.
  /// [password] is needed for [SignInMethod.email] only.
  Future<void> deleteAccount({String? password});
}
