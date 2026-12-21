import 'package:flutter_test/flutter_test.dart';
import 'package:house_expenses/features/expenses/domain/expense.dart';
import 'package:house_expenses/features/house/domain/house.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_app.dart';

void main() {
  testWidgets(
    'dashboard shows personal balance, latest three and all expenses',
    (tester) async {
      tester.view
        ..physicalSize = const Size(390, 780)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final houses = FakeHouseRepository()
        ..house = const House(
          id: 'h',
          name: 'بيتنا',
          inviteCode: 'ABCD2345',
          members: [(id: '1', name: 'علي'), (id: '2', name: 'سامي')],
        );
      final expenses = FakeExpenses();
      for (var i = 1; i <= 4; i++) {
        expenses.items.add(
          Expense(
            id: '$i',
            description: 'مصروف $i',
            payerId: i == 1 ? '1' : '2',
            amount: 30000,
            date: DateTime.now(),
            participantIds: ['1', '2'],
          ),
        );
      }
      await pumpApp(tester, FakeAuthService(emailUser), houses, expenses);
      expect(find.text('1,200 ₺'), findsOneWidget);
      expect(find.text('600 ₺'), findsOneWidget);
      expect(find.text('لك'), findsOneWidget);
      expect(find.text('150 ₺'), findsOneWidget);
      expect(find.text('450 ₺'), findsOneWidget);
      expect(find.text('عليك'), findsOneWidget);
      expect(
        tester.getCenter(find.text('حصتك')).dx,
        greaterThan(tester.getCenter(find.text('دفعت')).dx),
      );
      expect(find.text('مصروف 3'), findsOneWidget);
      expect(find.text('مصروف 4'), findsNothing);
      await tester.tap(find.text('عرض الكل'));
      await tester.pumpAndSettle();
      expect(find.text('مصروف 4'), findsOneWidget);
      await tester.tap(find.text('الرئيسية'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('الشهر السابق'));
      await tester.pumpAndSettle();
      expect(find.text('لا توجد مصاريف بعد'), findsOneWidget);
      expect(find.text('1,200 ₺'), findsNothing);
      await tester.tap(find.byTooltip('الشهر التالي'));
      await tester.pumpAndSettle();
      await expenses.save(
        'h',
        Expense(
          id: 'long',
          description: 'إيجار',
          payerId: '1',
          amount: 999999999999999,
          date: DateTime.now(),
          participantIds: ['2'],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('10,000,000,001,199.99 ₺'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
