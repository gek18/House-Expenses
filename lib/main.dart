import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'data/local_ledger.dart';
import 'core/appearance.dart';
import 'core/launch_screen.dart';
import 'core/midnight.dart';
import 'features/auth/data/supabase_auth_service.dart';
import 'features/auth/presentation/auth_view_model.dart';
import 'features/expenses/data/supabase_expense_repository.dart';
import 'features/expenses/presentation/expenses_view_model.dart';
import 'features/house/data/supabase_house_repository.dart';
import 'features/house/presentation/house_view_model.dart';
import 'services/supabase_client.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _Startup());
}

class _Startup extends StatefulWidget {
  const _Startup();
  @override
  State<_Startup> createState() => _StartupState();
}

class _StartupState extends State<_Startup>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress;
  bool _markPainted = false;

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        // The first frame already painted the static, complete mark.
        _progress.value = 1.0;
        setState(() => _markPainted = true);
      } else {
        _progress.forward().then<void>((_) {
          // The last tick precedes painting.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _markPainted = true);
          });
        });
      }
    });
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  // Run platform initialization alongside the first frame.
  Future<ThemeMode> _app = loadAppearance();
  Widget? _readyApp;

  @override
  Widget build(BuildContext context) => FutureBuilder<ThemeMode>(
    future: _app,
    builder: (context, snapshot) {
      if (!_markPainted || snapshot.connectionState != ConnectionState.done) {
        return LaunchScreen(_progress);
      }
      if (snapshot.hasError) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: midnightTheme,
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.rtl,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 16,
                  children: [
                    const Text('تعذّر بدء التطبيق'),
                    FilledButton(
                      onPressed: () => setState(() => _app = loadAppearance()),
                      child: const Text('حاول مرة أخرى'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }
      return _readyApp ??= composeApp(
        launch: _progress,
        appearance: snapshot.requireData,
      );
    },
  );
}

Widget composeApp({
  Animation<double>? launch,
  ThemeMode appearance = ThemeMode.system,
}) {
  return ProviderScope(
    overrides: [
      initialAppearanceProvider.overrideWithValue(appearance),
      authServiceProvider.overrideWith(
        (ref) => SupabaseAuthService(
          ref.watch(supabaseClientProvider.future),
          GoogleSignIn.instance,
          ref.watch(ledgerProvider),
        ),
      ),
      houseRepositoryProvider.overrideWith((ref) {
        final uid = ref.watch(userProvider.select((s) => s.value?.id));
        final repository = SupabaseHouseRepository(
          ref.watch(supabaseClientProvider).requireValue,
          uid ?? '',
          ref.watch(ledgerProvider).account(uid ?? ''),
        );
        ref.onDispose(repository.dispose);
        return repository;
      }),
      expenseRepositoryProvider.overrideWith((ref) {
        final uid = ref.watch(userProvider.select((s) => s.value?.id));
        final homes =
            ref.watch(houseRepositoryProvider) as SupabaseHouseRepository;
        final repository = SupabaseExpenseRepository(
          ref.watch(supabaseClientProvider).requireValue,
          uid ?? '',
          homes.revisions,
          homes.ledger,
        );
        ref.onDispose(repository.dispose);
        return repository;
      }),
    ],
    child: HouseExpensesApp(launch: launch, mobileServices: !localIntegration),
  );
}
