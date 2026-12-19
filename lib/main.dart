import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/midnight.dart';
import 'features/auth/data/firebase_auth_service.dart';
import 'features/auth/presentation/auth_view_model.dart';
import 'features/expenses/data/firestore_expense_repository.dart';
import 'features/expenses/presentation/expenses_view_model.dart';
import 'features/house/data/firestore_house_repository.dart';
import 'features/house/presentation/house_view_model.dart';
import 'firebase_options.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _Startup());
}

class _Startup extends StatefulWidget {
  const _Startup();
  @override
  State<_Startup> createState() => _StartupState();
}

class _StartupState extends State<_Startup> {
  // Run platform initialization alongside the first frame.
  Future<Widget> _app = _load();

  static Future<Widget> _load() async {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    return composeApp();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Widget>(
    future: _app,
    builder: (context, snapshot) {
      if (snapshot.hasData) return snapshot.requireData;
      if (snapshot.hasError &&
          snapshot.connectionState == ConnectionState.done) {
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
                      onPressed: () => setState(() => _app = _load()),
                      child: const Text('حاول مرة أخرى'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }
      return const ColoredBox(
        color: Midnight.background,
        child: Center(child: HouseMark(size: 52)),
      );
    },
  );
}

/// The app with its real services. Firebase must be initialized first.
Widget composeApp() {
  late final houses = FirestoreHouseRepository(FirebaseFirestore.instance);
  return ProviderScope(
    overrides: [
      authServiceProvider.overrideWithValue(
        FirebaseAuthService(
          FirebaseAuth.instance,
          GoogleSignIn.instance,
          deleteUserData: (id) => houses.leaveHouse(id),
        ),
      ),
      houseRepositoryProvider.overrideWith((ref) => houses),
      expenseRepositoryProvider.overrideWith(
        (ref) => FirestoreExpenseRepository(FirebaseFirestore.instance),
      ),
    ],
    child: const HouseExpensesApp(),
  );
}
