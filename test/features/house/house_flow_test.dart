import 'package:flutter_test/flutter_test.dart';
import 'package:house_expenses/features/house/domain/house_repository.dart';
import 'package:house_expenses/features/house/domain/invite_code.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_app.dart';

void main() {
  Future<void> fill(WidgetTester tester, String field, String text) =>
      tester.enterText(find.byKey(Key(field)), text);

  testWidgets('a new house opens, shows its code, and can be left', (
    tester,
  ) async {
    final houses = FakeHouseRepository();
    await pumpApp(tester, FakeAuthService(emailUser), houses);
    await fill(tester, 'memberName', ' وسام ');
    await fill(tester, 'houseName', 'بيتنا');
    await tester.tap(find.text('إنشاء البيت'));
    await tester.pumpAndSettle();
    expect(houses.calls, ['create بيتنا as وسام']);
    expect(find.text('لا توجد مصاريف بعد'), findsOneWidget);

    await tester.tap(find.byTooltip('السكان ورمز الدعوة'));
    await tester.pumpAndSettle();
    expect(find.text('ABCD2345'), findsOneWidget);
    expect(find.text('وسام (أنت)'), findsOneWidget);

    await tester.tap(find.text('مغادرة البيت'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مغادرة'));
    await tester.pumpAndSettle();
    expect(houses.calls.last, 'leave h');
    expect(find.text('بيت جديد'), findsOneWidget);
  });

  testWidgets('joining accepts a loosely typed code', (tester) async {
    final houses = FakeHouseRepository();
    await pumpApp(tester, FakeAuthService(emailUser), houses);
    await tester.tap(find.text('عندي رمز'));
    await tester.pumpAndSettle();
    await fill(tester, 'memberName', 'وسام');
    await fill(tester, 'code', 'abcd-2345 ');
    await tester.tap(find.text('انضمام'));
    await tester.pumpAndSettle();

    expect(houses.calls, ['join ABCD2345 as وسام']);
    expect(find.text('بيت الطلاب'), findsOneWidget);
  });

  testWidgets('a concurrent membership is explained', (tester) async {
    final houses = FakeHouseRepository()..failure = HouseFailure.alreadyMember;
    await pumpApp(tester, FakeAuthService(emailUser), houses);
    await fill(tester, 'memberName', 'وسام');
    await fill(tester, 'houseName', 'بيتنا');
    await tester.tap(find.text('إنشاء البيت'));
    await tester.pumpAndSettle();
    expect(find.textContaining('أنت عضو في بيت بالفعل'), findsOneWidget);
  });

  testWidgets('a wrong code is explained', (tester) async {
    final houses = FakeHouseRepository()..failure = HouseFailure.invalidCode;
    await pumpApp(tester, FakeAuthService(emailUser), houses);
    await tester.tap(find.text('عندي رمز'));
    await tester.pumpAndSettle();
    await fill(tester, 'memberName', 'وسام');
    await fill(tester, 'code', 'short');
    await tester.tap(find.text('انضمام'));
    await tester.pumpAndSettle();
    expect(houses.calls, isEmpty);

    await fill(tester, 'code', 'ABCD2345');
    await tester.tap(find.text('انضمام'));
    await tester.pumpAndSettle();
    expect(find.textContaining('لا يوجد بيت بهذا الرمز'), findsOneWidget);
  });

  testWidgets('house setup fits a small phone with large text', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 568)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await pumpApp(tester, FakeAuthService(emailUser));
    expect(tester.takeException(), isNull);
  });

  test('generated codes are valid and differ', () {
    final codes = {for (var i = 0; i < 100; i++) newInviteCode()};
    expect(codes, hasLength(100));
    expect(codes.map(parseInviteCode), codes);
  });
}
