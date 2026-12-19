import 'package:flutter_test/flutter_test.dart';
import 'package:house_expenses/core/currency.dart';
import 'package:house_expenses/features/expenses/domain/expense.dart';
import 'package:house_expenses/features/house/domain/house.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_app.dart';

void main() {
  final houses = FakeHouseRepository()
    ..house = const House(
      id: 'h',
      name: 'بيتنا',
      currency: Currency.kuwait,
      inviteCode: 'ABCD2345',
      members: [(id: '1', name: 'علي'), (id: '2', name: 'سامي')],
    );
  final bill = Expense(
    id: 'e',
    description: 'غاز',
    payerId: '2',
    amount: 1005,
    date: DateTime.now(),
    participantIds: ['1'],
  );

  testWidgets('month navigation, detailed statements and live removal', (
    tester,
  ) async {
    final expenses = FakeExpenses()..items.add(bill);
    await pumpApp(tester, FakeAuthService(emailUser), houses, expenses);
    await tester.tap(find.text('الحسابات'));
    await tester.pumpAndSettle();
    expect(find.text('دفع سامي عن علي (أنت)'), findsOneWidget);
    expect(find.text('عليك 1.005 د.ك'), findsWidgets);
    await tester.ensureVisible(find.text('علي (أنت)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('علي (أنت)'));
    await tester.pumpAndSettle();
    expect(find.text('غاز'), findsOneWidget);
    await tester.tap(find.byTooltip('الشهر السابق'));
    await tester.pumpAndSettle();
    expect(find.text('لا توجد مصاريف لهذا الشهر'), findsOneWidget);
    expect(find.text('غاز'), findsNothing);
    await tester.tap(find.byTooltip('الشهر التالي'));
    await tester.pumpAndSettle();
    expect(find.text('دفع سامي عن علي (أنت)'), findsOneWidget);
    await expenses.remove('h', 'e');
    await tester.pumpAndSettle();
    expect(find.text('لا توجد مصاريف لهذا الشهر'), findsOneWidget);
  });

  testWidgets('small RTL phone with large text', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 568)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await pumpApp(
      tester,
      FakeAuthService(emailUser),
      houses,
      FakeExpenses()..items.add(bill),
    );
    await tester.tap(find.text('الحسابات'));
    await tester.pumpAndSettle();
    expect(find.text('إجمالي مصاريف الشهر'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
