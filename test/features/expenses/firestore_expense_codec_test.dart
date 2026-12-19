import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:house_expenses/features/expenses/data/firestore_expense_codec.dart';
import 'package:house_expenses/features/expenses/data/firestore_expense_repository.dart';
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
  test('existing Firestore wire format preserves calendar day, payer and minor units', () {
    final data = FirestoreExpenseCodec.encode(expense);
    expect(data, {
      'description': 'خبز',
      'payerId': 'me',
      'amount': 1005,
      'day': Timestamp.fromDate(DateTime.utc(2024, 2, 29)),
      'participants': ['x', 'y'],
    });
    final bill = FirestoreExpenseCodec.decode('e', data);
    expect(bill.id, 'e');
    expect(bill.date, DateTime(2024, 2, 29));
    expect(bill.shares, expense.shares);
    expect(bill.reimbursable, 1005);
  });
  test('invalid documents return a domain failure', () {
    final data = FirestoreExpenseCodec.encode(expense);
    for (final invalid in [
      {'amount': 0},
      {'participants': []},
      {
        'participants': [12],
      },
      {'day': null},
    ]) {
      expect(
        () => FirestoreExpenseCodec.decode('e', {...data, ...invalid}),
        throwsA(ExpenseFailure.invalidData),
      );
    }
  });
  test('Firebase failures mapped at data boundary', () {
    expect(
      expenseFailureFromCode('permission-denied'),
      ExpenseFailure.forbidden,
    );
    expect(expenseFailureFromCode('deadline-exceeded'), ExpenseFailure.network);
    expect(expenseFailureFromCode('not-found'), ExpenseFailure.missing);
    expect(expenseFailureFromCode('other'), ExpenseFailure.unknown);
  });
}
