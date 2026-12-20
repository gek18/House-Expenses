import 'package:flutter_test/flutter_test.dart';
import 'package:house_expenses/features/expenses/domain/expense.dart';
import 'package:house_expenses/features/house/domain/house.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_app.dart';

void main() {
  Future<void> launch(WidgetTester tester) async {
    final houses = FakeHouseRepository()
      ..house = const House(
        id: 'h',
        name: 'بيتنا',
        inviteCode: 'ABCD2345',
        members: [(id: '1', name: 'وسام'), (id: '2', name: 'أحمد')],
      );
    final data = FakeExpenses();
    for (final (id, other, title) in [
      ('1', '2', 'إنترنت'),
      ('2', '1', 'خبز'),
    ]) {
      data.items.add(
        Expense(
          id: id,
          description: title,
          payerId: id,
          amount: 1000,
          date: DateTime.now(),
          participantIds: [other],
        ),
      );
    }
    await pumpApp(tester, FakeAuthService(emailUser), houses, data);
  }

  testWidgets('combine Arabic search and filters then clear empty results', (
    tester,
  ) async {
    await launch(tester);
    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.text('المصاريف'));
    await tester.enterText(find.byType(TextField), 'احمد');
    await tester.pumpAndSettle();
    expect(find.text('خبز'), findsOneWidget);
    expect(find.text('إنترنت'), findsNothing);
    await tap(find.byTooltip('تصفية المصاريف'));
    await tap(find.widgetWithText(InkWell, 'دفعتها أنا').last);
    expect(find.text('لا توجد مصاريف مطابقة'), findsOneWidget);
    await tap(find.text('عرض كل المصاريف'));
    expect(find.text('إنترنت'), findsOneWidget);
    await tap(find.byTooltip('تصفية المصاريف'));
    await tap(find.widgetWithText(InkWell, 'ضمن حصتي').last);
    expect(find.text('خبز'), findsOneWidget);
    expect(find.text('إنترنت'), findsNothing);
  });
  testWidgets(
    'review both directions before leaving even at zero net balance',
    (tester) async {
      await launch(tester);
      await tester.tap(find.text('السكان'));
      await tester.pumpAndSettle();
      expect(find.text('مشاركة الدعوة'), findsOneWidget);
      await tester.ensureVisible(find.text('مغادرة البيت'));
      await tester.tap(find.text('مغادرة البيت'));
      await tester.pumpAndSettle();
      expect(find.text('دفعت عن أحمد 10 ₺'), findsOneWidget);
      expect(find.text('دفع عنك أحمد 10 ₺'), findsOneWidget);
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      expect(find.text('مغادرة البيت'), findsOneWidget);
    },
  );
}
