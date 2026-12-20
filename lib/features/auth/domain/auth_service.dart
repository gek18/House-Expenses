enum SignInMethod { email, google, apple }

const minimumPasswordLength = 8;

// Match Firebase Auth's non-alphanumeric character set.
const _passwordSymbols = r'''^$*.[]{}()?"!@#%&/\,><':;|_~`-''';

bool isValidNewPassword(String value) =>
    value.runes.length >= minimumPasswordLength &&
    value.contains(RegExp('[A-Z]')) &&
    value.contains(RegExp('[a-z]')) &&
    value.split('').any((character) => _passwordSymbols.contains(character));

typedef AppUser = ({
  String id,
  String? email,
  SignInMethod method,
  bool verified,
});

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
  cleanupUnavailable,
  appleRevocation,
  unverified,
  unknown,
}

abstract interface class AuthService {
  /// The signed-in user, or null. Emits on every sign-in and sign-out.
  Stream<AppUser?> get user;

  Future<void> signInWithEmail(String email, String password);
  Future<void> createAccount(String email, String password);
  Future<void> sendPasswordReset(String email);
  Future<void> sendVerification();
  Future<void> refreshSession();
  Future<void> signInWithGoogle();
  Future<void> signInWithApple();
  Future<void> signOut();

  /// Confirms the user's identity again, then deletes the account for good.
  /// [password] is needed for [SignInMethod.email] only.
  Future<void> deleteAccount({String? password});
}
