import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:house_expenses/features/auth/data/firebase_auth_service.dart';
import 'package:house_expenses/features/auth/domain/auth_service.dart';

import '../../support/fake_app.dart';

Future<void> fillForm(WidgetTester tester) async {
  await tester.enterText(find.byType(TextFormField).first, ' a@example.com ');
  await tester.enterText(find.byType(TextFormField).last, 'secret1');
}

void main() {
  test('new passwords require both cases and a symbol, digits optional', () {
    expect(isValidNewPassword('Abcdefg!'), isTrue);
    for (final value in ['Abcdef!', 'abcdefg!', 'ABCDEFG!', 'Abcdefg1', 'Abcdefg ']) {
      expect(isValidNewPassword(value), isFalse);
    }
  });

  testWidgets('email sign-in opens the app', (tester) async {
    final auth = FakeAuthService();
    await pumpApp(tester, auth);
    await fillForm(tester);
    await tester.tap(find.text('تسجيل الدخول'));
    await tester.pumpAndSettle();

    expect(auth.calls, ['signIn a@example.com secret1']);
    expect(find.text('بيت جديد'), findsOneWidget);
  });

  testWidgets(
    'registration requires a matching password and verified mailbox',
    (tester) async {
      final auth = FakeAuthService();
      await pumpApp(tester, auth);
      await tester.tap(find.text('ليس لديك حساب؟ أنشئ حساباً'));
      await tester.pumpAndSettle();
      expect(find.text('حساب جديد'), findsOneWidget);
      await fillForm(tester);
      await tester.enterText(find.byType(TextFormField).at(1), 'Different!');
      await tester.ensureVisible(find.text('إنشاء حساب'));
      await tester.tap(find.text('إنشاء حساب'));
      await tester.pumpAndSettle();
      expect(find.text('كلمتا السر غير متطابقتين'), findsOneWidget);
      expect(auth.calls, isEmpty);
      await tester.enterText(find.byType(TextFormField).at(1), 'secret1');
      await tester.tap(find.text('إنشاء حساب'));
      await tester.pumpAndSettle();
      expect(find.textContaining('8 خانات على الأقل'), findsWidgets);
      expect(auth.calls, isEmpty);
      await tester.enterText(find.byType(TextFormField).at(1), 'Abcdefg!');
      await tester.enterText(find.byType(TextFormField).last, 'Abcdefg!');
      await tester.ensureVisible(find.text('إنشاء حساب'));
      await tester.tap(find.text('إنشاء حساب'));
      await tester.pumpAndSettle();

      expect(auth.calls, ['create a@example.com Abcdefg!']);
      expect(find.text('أكّد بريدك الإلكتروني'), findsOneWidget);
      expect(find.text('بيت جديد'), findsNothing);
      await auth.signInWithEmail('a@example.com', 'Abcdefg!');
      await tester.pumpAndSettle();
      expect(find.text('بيت جديد'), findsOneWidget);
    },
  );

  testWidgets('invalid input never reaches the service', (tester) async {
    final auth = FakeAuthService();
    await pumpApp(tester, auth);
    await tester.tap(find.text('تسجيل الدخول'));
    await tester.pumpAndSettle();
    expect(find.text('اكتب بريداً إلكترونياً صحيحاً'), findsOneWidget);
    await tester.tap(find.text('نسيت كلمة السر؟'));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsOneWidget);
    expect(find.text('اكتب بريداً إلكترونياً صحيحاً'), findsNothing);
    expect(find.text('كلمة السر'), findsNothing);
    await tester.tap(find.text('إرسال رابط الاستعادة'));
    await tester.pumpAndSettle();

    expect(auth.calls, isEmpty);
    expect(find.text('اكتب بريداً إلكترونياً صحيحاً'), findsOneWidget);
  });

  testWidgets(
    'reset preserves email, clears passwords, supports retry and back',
    (tester) async {
      final auth = FakeAuthService()..failure = AuthFailure.network;
      await pumpApp(tester, auth);
      await fillForm(tester);
      await tester.tap(find.text('نسيت كلمة السر؟'));
      await tester.pumpAndSettle();
      expect(find.text('secret1'), findsNothing);
      await tester.tap(find.text('إرسال رابط الاستعادة'));
      await tester.pumpAndSettle();
      expect(find.textContaining('لا يوجد اتصال'), findsOneWidget);
      auth.failure = null;
      await tester.tap(find.text('إرسال رابط الاستعادة'));
      await tester.pumpAndSettle();
      expect(auth.calls.last, 'reset a@example.com');
      expect(find.text('تحقّق من بريدك'), findsOneWidget);
      await tester.tap(find.text('تعديل البريد الإلكتروني'));
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('تسجيل الدخول'), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField).last)
            .controller!
            .text,
        isEmpty,
      );
    },
  );

  testWidgets('a failure is shown, a cancelled sign-in is not', (tester) async {
    final auth = FakeAuthService()..failure = AuthFailure.network;
    await pumpApp(tester, auth);
    await tester.tap(find.text('المتابعة بحساب Google'));
    await tester.pumpAndSettle();
    expect(find.textContaining('لا يوجد اتصال'), findsOneWidget);

    auth.failure = AuthFailure.cancelled;
    await tester.tap(find.text('المتابعة بحساب Google'));
    await tester.pumpAndSettle();
    expect(find.textContaining('لا يوجد اتصال'), findsNothing);
    expect(find.text('المتابعة بحساب Google'), findsOneWidget);
  });

  testWidgets(
    'Apple is offered on iOS only',
    (tester) async {
      await pumpApp(tester, FakeAuthService());
      expect(
        find.text('المتابعة بحساب Apple'),
        defaultTargetPlatform == TargetPlatform.iOS
            ? findsOneWidget
            : findsNothing,
      );
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

  testWidgets('deleting the account asks for the password', (tester) async {
    final auth = FakeAuthService(emailUser);
    await pumpApp(tester, auth);
    await tester.tap(find.byTooltip('الإعدادات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الحساب'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('حذف الحساب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(auth.calls, isEmpty);

    await tester.tap(find.text('حذف الحساب'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'secret1');
    await tester.tap(find.text('حذف نهائي'));
    await tester.pumpAndSettle();
    expect(auth.calls, ['delete secret1']);
    expect(find.text('تسجيل الدخول'), findsOneWidget);
  });

  for (final (name, size) in [
    ('small phone', const Size(320, 568)),
    ('iPad', const Size(1032, 1376)),
    ('iPad landscape', const Size(1376, 1032)),
  ]) {
    testWidgets('sign-in fits a $name with large text', (tester) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await pumpApp(tester, FakeAuthService());

      expect(tester.takeException(), isNull);
      expect(
        Directionality.of(tester.element(find.byType(TextFormField).first)),
        TextDirection.rtl,
      );
      expect(
        tester.getSize(find.byType(TextFormField).first).width,
        lessThanOrEqualTo(420),
      );
    });
  }

  test('Firebase codes map to failures the user can act on', () {
    expect(
      authFailureFromCode('wrong-password'),
      AuthFailure.invalidCredentials,
    );
    expect(
      authFailureFromCode('account-exists-with-different-credential'),
      AuthFailure.emailInUse,
    );
    expect(authFailureFromCode('something-new'), AuthFailure.unknown);
  });
}
