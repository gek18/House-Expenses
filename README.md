# سجّلها - Sajelha

Arabic Flutter app for sharing household expenses on Android and iOS.

Supabase handles authentication, house membership, expense synchronization,
notifications and store verification. Drift stores the offline ledger and
pending edits. Firebase is used for Cloud Messaging delivery only.
The retired Flutter adapters in `tools/legacy_firebase` and the previous
CLI configuration in `firebase.legacy.json` are retained for reference.
Do not deploy the old Firebase functions, Firestore rules or Cloudflare relay
for this app.

## Local setup

Use the Flutter version pinned in `.fvmrc` with FVM. Run `fvm flutter pub get`.
Before building, restore the following Firebase client configuration files
from your own project or generate them with FlutterFire CLI.

- `lib/firebase_options.dart`
- `android/app/google-services.json`
- `ios/Runner/GoogleService-Info.plist` if required by your iOS setup

These files are excluded from Git. For a separate Firebase project, update
the Firebase project references and iOS Google sign-in settings accordingly.

The device integration scenario requires a local Supabase stack, the project
migrations, the local delete-account function, email confirmation enabled and
a Mailpit confirmation template containing only `{{ .Token }}`. Use a debug
build with `LOCAL_SUPABASE_TEST_KEY` set to the local publishable key and
localhost ports 54321 and 54324 forwarded. It uses a separate Drift file.
