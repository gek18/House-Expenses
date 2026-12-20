// Requires local Auth, Firestore and Functions emulators with the cleanup
// readiness document seeded in the local Firestore instance only.
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:house_expenses/features/house/domain/invite_code.dart';
import 'package:house_expenses/firebase_options.dart';
import 'package:house_expenses/main.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

const password = 'TestOnly!';
const usb = bool.fromEnvironment('USB_TEST');

Future<void> verifyLocalEmail(String email) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    final uri = Uri.http(
      usb ? '127.0.0.1:9099' : '10.0.2.2:9099',
      '/emulator/v1/projects/${Firebase.app().options.projectId}/oobCodes',
    );
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    final response = await request.close();
    final data = jsonDecode(await utf8.decoder.bind(response).join()) as Map;
    final code = (data['oobCodes'] as List).lastWhere(
      (entry) => entry['email'] == email && entry['requestType'] == 'VERIFY_EMAIL',
    );
    await FirebaseAuth.instance.applyActionCode(code['oobCode'] as String);
  } finally {
    client.close(force: true);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    // Before anything else, so nothing reaches the live project.
    // With adb reverse on a physical phone, pass --dart-define=USB_TEST=true.
    await FirebaseAuth.instance.useAuthEmulator(
      '127.0.0.1',
      9099,
      automaticHostMapping: !usb,
    );
    FirebaseFirestore.instance.useFirestoreEmulator(
      '127.0.0.1',
      8180,
      automaticHostMapping: !usb,
    );
    await FirebaseAuth.instance.signOut();
  });

  testWidgets('two housemates share expenses, check balances and leave', (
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
      await type(find.byType(TextFormField).first, email);
      await type(find.byType(TextFormField).at(1), password);
      await type(find.byType(TextFormField).last, password);
      await tap(find.text('إنشاء حساب'));
      await waitFor(find.text('أكّدت بريدي'));
      await waitFor(find.byWidgetPredicate(
        (widget) => widget is FilledButton && widget.onPressed != null,
      ));
      await verifyLocalEmail(email);
      await tap(find.text('أكّدت بريدي'));
      await waitFor(find.text('بيت جديد'));
    }

    Future<void> signOut() async {
      await tap(find.byTooltip('الإعدادات'));
      await tap(find.text('الحساب'));
      await tap(find.text('تسجيل الخروج'));
      await waitFor(find.text('نسيت كلمة السر؟'));
    }

    await tester.pumpWidget(composeApp());

    // Wisam creates the house.
    await register('wisam@example.com');
    await type(find.byKey(const Key('memberName')), 'وسام');
    await type(find.byKey(const Key('houseName')), 'بيت الطلاب');
    await tap(find.byKey(const Key('currency')));
    await type(find.byType(TextField).last, 'kwd');
    await tap(find.text('KWD'));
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

    // Ahmad pays for both residents, then corrects the amount.
    await tap(find.byTooltip('إضافة مصروف'));
    final fields = find.byType(TextFormField);
    await type(fields.first, '١٢٫٥٠٠');
    await type(fields.last, 'فاتورة الكهرباء');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.drag(find.byType(ListView).first, const Offset(0, -240));
    await tester.pump(const Duration(milliseconds: 500));
    await tap(find.text('معاينة التقسيم'));
    await waitFor(find.text('يرجع لك 6.250 د.ك'));
    await tap(find.text('حفظ المصروف'));
    await waitFor(find.text('فاتورة الكهرباء'));
    await waitFor(find.text('6.250 د.ك'));
    await tap(find.text('عرض الكل'));
    await tap(find.byTooltip('خيارات المصروف'));
    await tap(find.text('تعديل المصروف'));
    await type(fields.first, '20');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.drag(find.byType(ListView).first, const Offset(0, -240));
    await tester.pump(const Duration(milliseconds: 500));
    await tap(find.text('معاينة التقسيم'));
    await tap(find.text('حفظ المصروف'));
    await waitFor(find.text('20 د.ك'));
    await tap(find.text('الحسابات'));
    await waitFor(find.text('لك 10.000 د.ك'));
    await waitFor(find.text('دفع أحمد (أنت) عن وسام'));
    await tester.drag(find.byType(ListView).first, const Offset(0, -280));
    await tester.pump(const Duration(milliseconds: 500));
    await tap(find.text('وسام'));
    await waitFor(find.text('فاتورة الكهرباء'));
    await tap(find.byTooltip('الشهر السابق'));
    await waitFor(find.text('لا توجد مصاريف لهذا الشهر'));
    await tap(find.byTooltip('الشهر التالي'));
    await waitFor(find.text('لك 10.000 د.ك'));
    await tap(find.text('الرئيسية'));
    await signOut();
    await credentials('wisam@example.com', password);
    await tap(find.text('تسجيل الدخول'));
    await waitFor(find.text('فاتورة الكهرباء'));
    expect(find.byTooltip('خيارات المصروف'), findsNothing);
    await waitFor(find.text('عليك'));
    await signOut();
    await credentials('ahmad@example.com', password);
    await tap(find.text('تسجيل الدخول'));
    await tap(find.byTooltip('خيارات المصروف'));
    await tap(find.text('حذف المصروف'));
    await tap(find.text('حذف'));
    await waitFor(find.text('لا توجد مصاريف بعد'));
    // Ahmad deletes the account: a wrong password must not do it.
    await tap(find.byTooltip('الإعدادات'));
    await tap(find.text('الحساب'));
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
    for (var i = 0; i < 200 && find.text('أحمد').evaluate().isNotEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('أحمد'), findsNothing);

    // Leaving returns to house setup.
    await tap(find.text('مغادرة البيت'));
    await tap(find.text('مغادرة'));
    await waitFor(find.text('بيت جديد'));
  });
}
