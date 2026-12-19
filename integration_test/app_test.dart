// The whole app on an Android emulator, against local Firebase emulators:
// firebase emulators:exec --only auth,firestore --project house-expenses-app "fvm flutter test integration_test -d <device>"
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:house_expenses/features/house/domain/invite_code.dart';
import 'package:house_expenses/firebase_options.dart';
import 'package:house_expenses/main.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

const password = 'test-only-1';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    // Before anything else, so nothing reaches the live project.
    await FirebaseAuth.instance.useAuthEmulator('localhost', 9099);
    FirebaseFirestore.instance.useFirestoreEmulator('localhost', 8180);
    await FirebaseAuth.instance.signOut();
  });

  testWidgets('two housemates share a house, then one deletes their account', (
    tester,
  ) async {
    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 200; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (finder.evaluate().isNotEmpty) return;
      }
      final texts = find
          .byType(Text)
          .evaluate()
          .map((e) => (e.widget as Text).data);
      fail('Not shown: $finder. On screen: ${texts.join(' | ')}');
    }

    Future<void> tap(Finder finder) async {
      await waitFor(finder);
      await tester.ensureVisible(finder);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(finder);
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> type(Finder finder, String text) async {
      // Focus it the way a person does, so a field that cannot be used fails.
      await tap(finder);
      await tester.enterText(finder, text);
      await tester.pump();
      expect(
        find.descendant(of: finder, matching: find.text(text)),
        findsOneWidget,
      );
    }

    Future<void> credentials(String email, String password) async {
      await type(find.byType(TextFormField).first, email);
      await type(find.byType(TextFormField).last, password);
    }

    Future<void> register(String email) async {
      await tap(find.text('ليس لديك حساب؟ أنشئ حساباً'));
      await credentials(email, password);
      await tap(find.text('إنشاء حساب'));
      await waitFor(find.text('بيت جديد'));
    }

    Future<void> signOut() async {
      await tap(find.byTooltip('حسابي'));
      await tap(find.text('تسجيل الخروج'));
      await waitFor(find.text('نسيت كلمة السر؟'));
    }

    await tester.pumpWidget(composeApp());

    // Wisam creates the house.
    await register('wisam@example.com');
    await type(find.byKey(const Key('memberName')), 'وسام');
    await type(find.byKey(const Key('houseName')), 'بيت الطلاب');
    await tap(find.text('إنشاء البيت'));
    await tap(find.byTooltip('السكان ورمز الدعوة'));
    await waitFor(find.text('وسام (أنت)'));
    final code = find
        .byType(Text)
        .evaluate()
        .map((e) => (e.widget as Text).data ?? '')
        .firstWhere((text) => parseInviteCode(text) == text);
    await tap(find.byType(BackButton));
    await signOut();

    // Ahmad mistypes the code, then joins.
    await register('ahmad@example.com');
    await tap(find.text('عندي رمز'));
    await type(find.byKey(const Key('memberName')), 'أحمد');
    await type(find.byKey(const Key('code')), 'ZZZZ9999');
    await tap(find.text('انضمام'));
    await waitFor(find.textContaining('لا يوجد بيت بهذا الرمز'));
    await type(find.byKey(const Key('code')), code.toLowerCase());
    await tap(find.text('انضمام'));
    await waitFor(find.text('بيت الطلاب'));
    await tap(find.byTooltip('السكان ورمز الدعوة'));
    await waitFor(find.text('أحمد (أنت)'));
    await waitFor(find.text('وسام'));
    await tap(find.byType(BackButton));

    // Ahmad deletes the account: a wrong password must not do it.
    await tap(find.byTooltip('حسابي'));
    await tap(find.text('حذف الحساب'));
    await type(find.byType(TextField), 'wrong-password');
    await tap(find.text('حذف نهائي'));
    await waitFor(find.textContaining('غير صحيحة'));
    await tap(find.text('حذف الحساب'));
    await type(find.byType(TextField), password);
    await tap(find.text('حذف نهائي'));
    await waitFor(find.text('نسيت كلمة السر؟'));

    // The account is gone, and so is the name in the house.
    await credentials('ahmad@example.com', password);
    await tap(find.text('تسجيل الدخول'));
    await waitFor(find.textContaining('غير صحيحة'));
    await credentials('wisam@example.com', password);
    await tap(find.text('تسجيل الدخول'));
    await waitFor(find.text('بيت الطلاب'));
    await tap(find.byTooltip('السكان ورمز الدعوة'));
    await waitFor(find.text('وسام (أنت)'));
    expect(find.text('أحمد'), findsNothing);

    // Leaving returns to house setup.
    await tap(find.text('مغادرة البيت'));
    await tap(find.text('مغادرة'));
    await waitFor(find.text('بيت جديد'));
  });
}
