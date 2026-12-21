import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/monthly_accounts.dart';
import 'expenses_view_model.dart';

typedef AccountKey = ({ExpenseScope scope, Map<String, String> members});

/// Reuse the live monthly expense stream. There is no second ledger to sync.
final monthlyAccountsProvider = Provider.autoDispose
    .family<AsyncValue<AccountsViewModel>, AccountKey>((ref, key) {
      final month = ref.watch(expenseMonthProvider(key.scope));
      return ref
          .watch(monthlyExpensesProvider(key.scope))
          .whenData(
            (items) => AccountsViewModel(
              key,
              MonthlyAccounts(month, key.members.keys, items),
            ),
          );
    });

class AccountsViewModel {
  AccountsViewModel(this.key, this.accounts) {
    for (final payment in accounts.directPayments) {
      (_payments[payment.payer] ??= []).add(payment);
      (_payments[payment.participant] ??= []).add(payment);
    }
    final ids = accounts.statements.keys.toList()..sort();
    final counts = <String, int>{};
    for (final id in ids) {
      final name = key.members[id] ?? 'ساكن سابق';
      counts[name] = (counts[name] ?? 0) + 1;
    }
    final indexes = <String, int>{};
    for (final id in ids) {
      final name = key.members[id] ?? 'ساكن سابق';
      final number = indexes.update(name, (n) => n + 1, ifAbsent: () => 1);
      final label = counts[name]! > 1 ? '$name ($number)' : name;
      _names[id] = id == key.scope.userId ? '$label (أنت)' : label;
    }
  }
  final AccountKey key;
  final MonthlyAccounts accounts;
  final _payments = <String, List<DirectPayment>>{};
  Iterable<DirectPayment> paymentsFor(String id) => _payments[id] ?? const [];
  final _names = <String, String>{};
  String name(String id) => _names[id]!;
  Iterable<String> get orderedIds sync* {
    final me = key.scope.userId;
    if (_names.containsKey(me)) yield me;
    yield* _names.keys.where((id) => id != me);
  }
}
