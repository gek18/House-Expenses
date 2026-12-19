import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'features/auth/data/firebase_auth_service.dart';
import 'features/auth/presentation/auth_controller.dart';
import 'features/house/data/firestore_house_repository.dart';
import 'features/house/presentation/house_controller.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(composeApp());
}

/// The app with its real services. Firebase must be initialized first.
Widget composeApp() {
  final houses = FirestoreHouseRepository(FirebaseFirestore.instance);
  return ProviderScope(
    overrides: [
      authServiceProvider.overrideWithValue(
        FirebaseAuthService(
          FirebaseAuth.instance,
          GoogleSignIn.instance,
          deleteUserData: houses.leaveHouse,
        ),
      ),
      houseRepositoryProvider.overrideWithValue(houses),
    ],
    child: const HouseExpensesApp(),
  );
}
