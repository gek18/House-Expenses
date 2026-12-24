import 'expense.dart';

class SyncStatus {
  const SyncStatus({
    required this.ready,
    required this.pending,
    required this.conflicts,
    this.paused = false,
  });
  final bool ready, paused;
  final int pending;
  final List<({Expense expense, bool removed})> conflicts;
}

abstract interface class OfflineExpenses {
  Stream<SyncStatus> status(String home);
  void retry(String home);
  Future<void> discard(String home, String id);
}

enum ExpenseFailure implements Exception {
  notOwner,
  network,
  forbidden,
  missing,
  conflict,
  invalidData,
  unknown,
}

abstract interface class ExpenseRepository {
  Stream<List<Expense>> watchMonth(String houseId, DateTime month);
  Future<void> save(String houseId, Expense expense);
  Future<void> remove(String houseId, String id, {int expectedVersion = 0});
}
