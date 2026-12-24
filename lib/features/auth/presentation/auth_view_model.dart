import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/action_controller.dart';
import '../domain/auth_service.dart';

/// Overridden in `main` with the real service, and in tests with a fake.
final authServiceProvider = Provider<AuthService>(
  (ref) => throw UnimplementedError('authServiceProvider is not overridden'),
);

final userProvider = StreamProvider<AppUser?>(
  (ref) => ref.watch(authServiceProvider).user,
);

final authViewModelProvider =
    NotifierProvider.autoDispose<AuthViewModel, AsyncValue<void>>(
      AuthViewModel.new,
    );

class AuthViewModel extends ActionController {
  @override
  bool isSilent(Exception failure) => failure == AuthFailure.cancelled;

  AuthService get _auth => ref.read(authServiceProvider);

  Future<bool> submitEmail(
    String email,
    String password, {
    required bool creating,
  }) => perform(
    () => creating
        ? _auth.createAccount(email.trim(), password)
        : _auth.signInWithEmail(email.trim(), password),
  );
  Future<bool> resetPassword(String email) =>
      perform(() => _auth.sendPasswordReset(email.trim()));
  Future<bool> resend() => perform(_auth.sendVerification);
  Future<bool> confirmEmail(String email, String code) => perform(
    () => (_auth as EmailCodeAuth).confirmEmail(email.trim(), code.trim()),
  );
  Future<bool> recover(String email, String code, String password) => perform(
    () => (_auth as EmailCodeAuth).recoverPassword(
      email.trim(),
      code.trim(),
      password,
    ),
  );
  Future<bool> checkEmail() => perform(() async {
    final auth = _auth;
    await auth.refreshSession();
    final current = await auth.user.first;
    if (current != null && !current.verified) throw AuthFailure.unverified;
  });
  Future<bool> signInWithGoogle() => perform(_auth.signInWithGoogle);
  Future<bool> signInWithApple() => perform(_auth.signInWithApple);
  Future<bool> signOut() => perform(_auth.signOut);
  Future<bool> deleteAccount(String password) =>
      perform(() => _auth.deleteAccount(password: password));
}
