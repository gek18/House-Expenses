import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/house.dart';
import 'house_view_model.dart';
import 'house_error_text.dart';
import 'house_setup_screen.dart';

/// Shows [builder] once the user has a house, and house setup until then.
class HouseGate extends ConsumerWidget {
  const HouseGate({
    required this.userId,
    required this.onOpenAccount,
    required this.builder,
    super.key,
  });

  final String userId;
  final VoidCallback onOpenAccount;
  final Widget Function(House house) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Dismiss any expense editor, statement or confirmation from the old home.
    ref.listen(houseIdProvider(userId), (before, after) {
      if (before?.value != null &&
          after.hasValue &&
          before?.value != after.value) {
        Navigator.popUntil(context, (route) => route.isFirst);
      }
    });
    switch (ref.watch(houseIdProvider(userId))) {
      case AsyncData(value: null):
        return HouseSetupScreen(userId: userId, onOpenAccount: onOpenAccount);
      case AsyncData(value: final houseId?):
        return switch (ref.watch(houseProvider(houseId))) {
          AsyncData(:final value) => builder(value),
          AsyncError(:final error) => _LoadFailed(
            error,
            onRetry: () => ref.invalidate(houseProvider(houseId)),
          ),
          _ => const _Loading(),
        };
      case AsyncError(:final error):
        return _LoadFailed(
          error,
          onRetry: () => ref.invalidate(houseIdProvider(userId)),
        );
      default:
        return const _Loading();
    }
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}

class _LoadFailed extends StatelessWidget {
  const _LoadFailed(this.error, {required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          HouseErrorText(error),
          FilledButton(onPressed: onRetry, child: const Text('حاول مرة أخرى')),
        ],
      ),
    ),
  );
}
