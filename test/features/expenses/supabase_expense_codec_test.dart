import 'package:flutter_test/flutter_test.dart';
import 'package:house_expenses/features/expenses/data/supabase_expense_repository.dart';
import 'package:house_expenses/features/expenses/domain/expense.dart';
import 'package:house_expenses/features/expenses/domain/expense_repository.dart';

void main() {
  final expense = Expense(
    id: 'e',
    description: 'خبز',
    payerId: 'me',
    amount: 1005,
    date: DateTime(2024, 2, 29, 23, 55),
    participantIds: ['x', 'y'],
  );
  final data = {
    'id': 'e',
    'version': 1,
    'description': 'خبز',
    'payer_id': 'me',
    'amount': 1005,
    'day': '2024-02-29',
    'shares': {'x': 503, 'y': 502},
  };
  test('Supabase preserves calendar day, payer and minor units', () {
    final bill = SupabaseExpenseRepository.decodeExpense(data);
    expect(bill.payerId, expense.payerId);
    expect(bill.amount, expense.amount);
    expect(bill.description, expense.description);
    expect(bill.id, 'e');
    expect(bill.date, DateTime(2024, 2, 29));
    expect(bill.shares, expense.shares);
    expect(bill.reimbursable, 1005);
  });
  test('invalid documents return a domain failure', () {
    for (final invalid in [
      {'amount': 0},
      {'shares': <String, int>{}},
      {'shares': [12]},
      {'shares': {'x': 502, 'y': 503}},
      {'day': null},
      {'day': '2024-02-30'},
    ]) {
      expect(
        () => SupabaseExpenseRepository.decodeExpense({...data, ...invalid}),
        throwsA(ExpenseFailure.invalidData),
      );
    }
  });
  test('Supabase failures mapped at data boundary', () {
    expect(
      expenseFailureFromCode('not_a_member'),
      ExpenseFailure.forbidden,
    );
    expect(
      expenseFailureFromCode('timeout', code: '57014'),
      ExpenseFailure.network,
    );
    expect(expenseFailureFromCode('expense_missing'), ExpenseFailure.missing);
    expect(expenseFailureFromCode('other'), ExpenseFailure.unknown);
  });
}
