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

final authControllerProvider =
    NotifierProvider.autoDispose<AuthController, AsyncValue<void>>(
      AuthController.new,
    );

class AuthController extends ActionController {
  @override
  bool isSilent(Exception failure) => failure == AuthFailure.cancelled;

  Future<bool> run(Future<void> Function(AuthService auth) action) =>
      perform(() => action(ref.read(authServiceProvider)));
}
