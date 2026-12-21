import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/appearance.dart';
import 'core/launch_screen.dart';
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

class _StartupState extends State<_Startup> with SingleTickerProviderStateMixin {
  late final AnimationController _progress;
  bool _markPainted = false;

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    // Initialize Firebase in parallel, but finish the mark before transitioning.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        // The first frame already painted the static, complete mark.
        _progress.value = 1.0;
        setState(() => _markPainted = true);
      } else {
        _progress.forward().then<void>((_) {
          // The last tick precedes painting, even when Firebase is ready.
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
  Future<ThemeMode> _app = _load();
  Widget? _readyApp;

  static Future<ThemeMode> _load() async {
    final mode = loadAppearance();
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    // Enforcement is controlled per service in Firebase, not by activate().
    try {
      await FirebaseAppCheck.instance.activate(
        providerAndroid: const AndroidPlayIntegrityProvider(),
        providerApple: const AppleAppAttestProvider(),
      );
    } on Exception {
      // Monitoring must not block startup or expose attestation tokens.
      debugPrint('Firebase App Check initialization unavailable.');
    }
    return mode;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<ThemeMode>(
    future: _app,
    builder: (context, snapshot) {
      if (!_markPainted ||
          snapshot.connectionState != ConnectionState.done) {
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
      return _readyApp ??= composeApp(
        launch: _progress,
        appearance: snapshot.requireData,
      );
    },
  );
}

/// The app with its real services. Firebase must be initialized first.
Widget composeApp({
  Animation<double>? launch,
  ThemeMode appearance = ThemeMode.system,
}) {
  late final houses = FirestoreHouseRepository(FirebaseFirestore.instance);
  return ProviderScope(
    overrides: [
      initialAppearanceProvider.overrideWithValue(appearance),
      authServiceProvider.overrideWithValue(
        FirebaseAuthService(
          FirebaseAuth.instance,
          GoogleSignIn.instance,
          requestCleanup: (uid) async {
            final db = FirebaseFirestore.instance;
            // Offline writes must not let Auth deletion race ahead of the queue.
            await db.runTransaction<void>((tx) async {
              tx.set(db.collection('accountCleanup').doc(uid), {
                'requestedAt': FieldValue.serverTimestamp(),
                'nextCheckAt': FieldValue.serverTimestamp(),
              });
            });
          },
        ),
      ),
      houseRepositoryProvider.overrideWith((ref) => houses),
      expenseRepositoryProvider.overrideWith(
        (ref) => FirestoreExpenseRepository(FirebaseFirestore.instance),
      ),
    ],
    child: HouseExpensesApp(launch: launch),
  );
}
