import 'expense.dart';

abstract interface class ExpenseRepository {
  Stream<List<Expense>> watchMonth(String houseId, DateTime month);
  Future<void> save(String houseId, Expense expense);
  Future<void> remove(String houseId, String id);
}
