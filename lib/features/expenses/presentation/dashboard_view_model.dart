import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/expense.dart';
import '../domain/member_statement.dart';
import 'expenses_view_model.dart';

final dashboardProvider = Provider.autoDispose
    .family<AsyncValue<DashboardViewModel>, ExpenseScope>((ref, scope) {
      final month = ref.watch(expenseMonthProvider(scope));
      return ref
          .watch(monthlyExpensesProvider(scope))
          .whenData(
            (items) => DashboardViewModel(
              month: month,
              items: items,
              userId: scope.userId,
            ),
          );
    });

class DashboardViewModel {
  DashboardViewModel({
    required DateTime month,
    required List<Expense> items,
    required String userId,
  }) {
    final bills = <Expense>[];
    var sum = 0;
    for (final bill in items) {
      final d = bill.date;
      if (d.year != month.year || d.month != month.month) continue;
      final next = sum + bill.amount;
      if (next < sum) {
        throw StateError('Monthly amount exceeds supported range');
      }
      sum = next;
      bills.add(bill);
    }
    total = sum;
    statement = MemberStatement(
      userId,
      bills,
      year: month.year,
      month: month.month,
    );
    recent = List.unmodifiable(bills.take(3));
  }
  late final int total;
  late final MemberStatement statement;
  late final List<Expense> recent;
}
