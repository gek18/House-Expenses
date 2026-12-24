enum SignInMethod { email, google, apple }

const minimumPasswordLength = 8;

// Symbols accepted by the app's password form.
const _passwordSymbols = r'''^$*.[]{}()?"!@#%&/\,><':;|_~`-''';

bool isValidNewPassword(String value, {bool requireDigit = false}) =>
    value.runes.length >= minimumPasswordLength &&
    (!requireDigit || value.contains(RegExp('[0-9]'))) &&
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
  invalidCode,
  unchangedPassword,
  unknown,
}

abstract interface class EmailCodeAuth implements AuthService {
  Future<void> confirmEmail(String email, String code);
  Future<void> recoverPassword(String email, String code, String password);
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
