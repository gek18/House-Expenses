# House Expenses

Arabic Flutter app for sharing household expenses on Android and iOS.

## Local setup

Use the Flutter version pinned in `.fvmrc` with FVM. Run `fvm flutter pub get`.
Before building, restore the following Firebase client configuration files
from your own project or generate them with FlutterFire CLI.

- `lib/firebase_options.dart`
- `android/app/google-services.json`
- `ios/Runner/GoogleService-Info.plist` if required by your iOS setup

These files are excluded from Git. For a separate Firebase project, update
the Firebase project references and iOS Google sign-in settings accordingly.
