import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/app_name.dart';
import 'services/house_services.dart';
import 'services/supabase_client.dart';
import 'core/appearance.dart';
import 'core/launch_screen.dart';
import 'core/midnight.dart';
import 'features/auth/presentation/account_screen.dart';
import 'features/auth/presentation/auth_view_model.dart';
import 'features/auth/presentation/sign_in_screen.dart';
import 'features/auth/presentation/verify_email_screen.dart';
import 'features/expenses/presentation/expenses_screen.dart';
import 'features/expenses/presentation/leave_review.dart';
import 'features/house/presentation/house_gate.dart';
import 'features/house/presentation/house_screen.dart';

/// The only place that knows more than one feature.
class HouseExpensesApp extends ConsumerWidget {
  const HouseExpensesApp({super.key, this.launch, this.mobileServices = false});
  final bool mobileServices;

  final Animation<double>? launch;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
    title: appName,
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
    home: _SessionGate(launch, mobileServices),
  );
}

class _SessionGate extends ConsumerStatefulWidget {
  const _SessionGate(this.launch, this.mobileServices);
  final bool mobileServices;
  final Animation<double>? launch;
  @override
  ConsumerState<_SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends ConsumerState<_SessionGate> {
  late final AppLifecycleListener _lifecycle;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _refresh();
  }

  Future<void> _refresh() async {
    if (_refreshing || ref.read(authViewModelProvider).isLoading) return;
    _refreshing = true;
    try {
      await ref.read(authServiceProvider).refreshSession();
    } on Exception {
      // Keep the current session on transient network failures.
    } finally {
      _refreshing = false;
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(userProvider, (previous, next) {
      final before = previous?.asData?.value;
      final after = next.asData?.value;
      if (before != null &&
          next.hasValue &&
          (before.id != after?.id || before.verified != after?.verified)) {
        Navigator.popUntil(context, (route) => route.isFirst);
      }
    });
    final launch = widget.launch;
    final state = ref.watch(userProvider);
    final progress = launch ?? const AlwaysStoppedAnimation(1.0);
    if (state is AsyncLoading) return LaunchScreen(progress);
    final page = switch (state) {
      AsyncData(value: null) => const SignInScreen(),
      AsyncData(value: final user?) when !user.verified => VerifyEmailScreen(
        email: user.email ?? '',
      ),
      AsyncData(value: final user?) => _SignedInHome(
        key: ValueKey(user.id),
        userId: user.id,
        mobileServices: widget.mobileServices,
      ),
      AsyncError() => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () {
              if (ref.read(supabaseClientProvider).hasError) {
                ref.invalidate(supabaseClientProvider);
              }
              ref.invalidate(userProvider);
            },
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
              child: Opacity(opacity: opacity, child: LaunchScreen(progress)),
            ),
        ],
      ),
    );
  }
}

class _SignedInHome extends StatelessWidget {
  const _SignedInHome({
    super.key,
    required this.userId,
    required this.mobileServices,
  });
  final bool mobileServices;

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
      builder: (house) {
        final memberId = house.currentMemberId ?? userId;
        final screen = ExpensesScreen(
          key: ValueKey((house.id, memberId)),
          houseId: house.id,
          currency: house.currency,
          houseName: house.name,
          payerId: memberId,
          members: {for (final m in house.members) m.id: m.name},
          onOpenHouse: () => open(
            HouseScreen(
              userId: userId,
              houseId: house.id,
              leaveReview: LeaveReview(
                currency: house.currency,
                account: (
                  scope: (houseId: house.id, userId: memberId),
                  members: {for (final m in house.members) m.id: m.name},
                ),
              ),
            ),
          ),
          onOpenAccount: openAccount,
        );
        if (!mobileServices) return screen;
        return HouseServices(
          key: ValueKey((userId, house.id)),
          uid: userId,
          houseId: house.id,
          members: house.members.length,
          billingRevision: house.billingRevision,
          child: screen,
        );
      },
    );
  }
}
