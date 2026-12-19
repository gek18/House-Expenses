import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/expense.dart';
import '../domain/expense_repository.dart';

final expenseRepositoryProvider = Provider<ExpenseRepository>(
  (ref) => throw StateError('Missing ExpenseRepository'),
);

final monthlyExpensesProvider = StreamProvider.autoDispose
    .family<List<Expense>, ({String houseId, String userId, DateTime month})>(
      (ref, key) => ref
          .watch(expenseRepositoryProvider)
          .watchMonth(key.houseId, key.month),
    );
