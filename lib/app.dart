import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/midnight.dart';
import 'features/auth/presentation/account_screen.dart';
import 'features/auth/presentation/auth_view_model.dart';
import 'features/auth/presentation/sign_in_screen.dart';
import 'features/expenses/presentation/expenses_screen.dart';
import 'features/house/presentation/house_gate.dart';
import 'features/house/presentation/house_screen.dart';

/// The only place that knows more than one feature.
class HouseExpensesApp extends StatelessWidget {
  const HouseExpensesApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'مصاريف البيت',
    debugShowCheckedModeBanner: false,
    theme: midnightTheme,
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: const _SessionGate(),
  );
}

class _SessionGate extends ConsumerWidget {
  const _SessionGate();
  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      switch (ref.watch(userProvider)) {
        AsyncData(value: null) => const SignInScreen(),
        AsyncData(value: final user?) => _SignedInHome(userId: user.id),
        AsyncError() => const Scaffold(
          body: Center(child: Text('حدث خطأ. أعد فتح التطبيق.')),
        ),
        _ => const Scaffold(body: Center(child: HouseMark(size: 52))),
      };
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
        onOpenHouse: () => open(HouseScreen(userId: userId, houseId: house.id)),
        onOpenAccount: openAccount,
      ),
    );
  }
}
