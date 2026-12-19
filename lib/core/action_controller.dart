import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Runs one user action at a time and exposes its progress or failure.
abstract class ActionController extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  /// Failures the user caused on purpose, which need no message.
  bool isSilent(Exception failure) => false;

  /// Returns whether [action] succeeded.
  Future<bool> perform(Future<void> Function() action) async {
    if (state.isLoading) return false;
    state = const AsyncLoading();
    try {
      await action();
      if (ref.mounted) state = const AsyncData(null);
      return true;
    } on Exception catch (failure, stack) {
      if (ref.mounted) {
        state = isSilent(failure)
            ? const AsyncData(null)
            : AsyncError(failure, stack);
      }
      return false;
    }
  }
}
