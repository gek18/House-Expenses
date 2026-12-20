import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/appearance.dart';
import 'core/launch_screen.dart';
import 'core/midnight.dart';
import 'features/auth/presentation/account_screen.dart';
import 'features/auth/presentation/auth_view_model.dart';
import 'features/auth/presentation/sign_in_screen.dart';
import 'features/expenses/presentation/expenses_screen.dart';
import 'features/expenses/presentation/leave_review.dart';
import 'features/house/presentation/house_gate.dart';
import 'features/house/presentation/house_screen.dart';

/// The only place that knows more than one feature.
class HouseExpensesApp extends ConsumerWidget {
  const HouseExpensesApp({super.key, this.launch});

  final Animation<double>? launch;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
    title: 'مصاريف البيت',
    debugShowCheckedModeBanner: false,
    theme: ivoryTheme,
    darkTheme: midnightTheme,
    themeMode: ref.watch(appearanceProvider),
    builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
      value: Theme.of(context).brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: child!,
    ),
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: _SessionGate(launch),
  );
}

class _SessionGate extends ConsumerWidget {
  const _SessionGate(this.launch);
  final Animation<double>? launch;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(userProvider);
    final progress = launch ?? const AlwaysStoppedAnimation(1.0);
    if (state is AsyncLoading) return LaunchScreen(progress);
    final page = switch (state) {
      AsyncData(value: null) => const SignInScreen(),
      AsyncData(value: final user?) => _SignedInHome(userId: user.id),
      AsyncError() => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => ref.invalidate(userProvider),
            child: const Text('تعذّر تحميل حسابك. أعد المحاولة'),
          ),
        ),
      ),
      _ => LaunchScreen(progress),
    };
    // Fade out the completed launch mark once the session is ready.
    if (launch == null || MediaQuery.disableAnimationsOf(context)) return page;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1.0, end: 0.0),
      duration: const Duration(milliseconds: 160),
      child: page,
      builder: (_, opacity, content) => Stack(
        fit: StackFit.expand,
        children: [
          content!,
          if (opacity > 0)
            IgnorePointer(
              child: Opacity(
                opacity: opacity,
                child: LaunchScreen(progress),
              ),
            ),
        ],
      ),
    );
  }
}

class _SignedInHome extends StatelessWidget {
  const _SignedInHome({required this.userId});

  final String userId;

  @override
  Widget build(BuildContext context) {
    void open(Widget screen) => Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => screen),
    );
    void openAccount() => open(const AccountScreen());

    return HouseGate(
      userId: userId,
      onOpenAccount: openAccount,
      builder: (house) => ExpensesScreen(
        key: ValueKey((house.id, userId)),
        houseId: house.id,
        currency: house.currency,
        houseName: house.name,
        payerId: userId,
        members: {for (final m in house.members) m.id: m.name},
        onOpenHouse: () => open(
          HouseScreen(
            userId: userId,
            houseId: house.id,
            leaveReview: LeaveReview(
              currency: house.currency,
              account: (
                scope: (houseId: house.id, userId: userId),
                members: {for (final m in house.members) m.id: m.name},
              ),
            ),
          ),
        ),
        onOpenAccount: openAccount,
      ),
    );
  }
}
