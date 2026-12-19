import 'package:flutter_test/flutter_test.dart';
import 'package:house_expenses/features/expenses/domain/expense.dart';
import 'package:house_expenses/features/house/domain/house.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_app.dart';

void main() {
  testWidgets('other residents can read but have no edit or delete menu', (
    tester,
  ) async {
    final houses = FakeHouseRepository()
      ..house = const House(
        id: 'h',
        name: 'بيتنا',
        inviteCode: 'ABCD2345',
        members: [(id: '1', name: 'علي'), (id: '2', name: 'سامي')],
      );
    final expenses = FakeExpenses()
      ..items.add(
        Expense(
          id: 'e',
          description: 'ماء',
          payerId: '2',
          amount: 123,
          date: DateTime.now(),
          participantIds: ['1'],
        ),
      );
    await pumpApp(tester, FakeAuthService(emailUser), houses, expenses);
    expect(find.text('ماء'), findsOneWidget);
    expect(find.byTooltip('خيارات المصروف'), findsNothing);
  });
  testWidgets('search, save, edit and delete a three-decimal bill', (
    tester,
  ) async {
    final houses = FakeHouseRepository();
    final expenses = FakeExpenses();
    await pumpApp(tester, FakeAuthService(emailUser), houses, expenses);
    Future<void> tap(Finder finder) async {
      await tester.pumpAndSettle();
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.enterText(find.byKey(const Key('memberName')), 'علي');
    await tester.enterText(find.byKey(const Key('houseName')), 'بيتنا');
    await tap(find.byKey(const Key('currency')));
    await tester.enterText(find.byType(TextField).last, 'kwd');
    await tap(find.text('KWD'));
    await tap(find.text('إنشاء البيت'));
    expect(houses.house!.currency.code, 'KWD');
    await tap(find.byTooltip('إضافة مصروف'));
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.first, '١٫٠٠٥');
    await tester.enterText(fields.last, 'قهوة');
    await tap(find.text('معاينة التقسيم'));
    await tap(find.text('حفظ المصروف'));
    expect(expenses.items.single.amount, 1005);
    await tap(find.byTooltip('الشهر السابق'));
    expect(find.text('قهوة'), findsNothing);
    await tap(find.byTooltip('الشهر التالي'));
    expect(find.text('قهوة'), findsOneWidget);
    await tap(find.byTooltip('خيارات المصروف'));
    await tap(find.text('تعديل المصروف'));
    await tester.enterText(fields.first, '2.100');
    await tap(find.text('معاينة التقسيم'));
    await tap(find.text('حفظ المصروف'));
    expect(expenses.items.single.amount, 2100);
    await tap(find.byTooltip('خيارات المصروف'));
    await tap(find.text('حذف المصروف'));
    await tap(find.text('حذف'));
    expect(expenses.items, isEmpty);
  });

  testWidgets('preview shares with and without the payer', (tester) async {
    final houses = FakeHouseRepository()
      ..house = const House(
        id: 'h',
        name: 'بيتنا',
        inviteCode: 'ABCD2345',
        members: [(id: '1', name: 'وسام'), (id: '2', name: 'سامي')],
      );
    await pumpApp(tester, FakeAuthService(emailUser), houses);
    Future<void> tap(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tester.tap(find.byTooltip('إضافة مصروف'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.first, '١٠٫٠١');
    await tester.enterText(fields.last, 'خبز');
    await tester.pumpAndSettle();
    await tap('معاينة التقسيم');
    expect(find.text('5.01 ₺'), findsOneWidget);
    expect(find.text('يرجع لك 5.00 ₺'), findsOneWidget);
    await tap('رجوع');
    await tap('وسام (أنت)');
    await tap('معاينة التقسيم');
    expect(find.text('يرجع لك 10.01 ₺'), findsOneWidget);
    await tap('رجوع');
    await tap('سامي');
    expect(find.text('اختر مشاركاً واحداً على الأقل'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
  });
}
