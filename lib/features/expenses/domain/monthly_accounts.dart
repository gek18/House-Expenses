import 'expense.dart';
import 'member_statement.dart';

/// Actual expenses paid on another resident's behalf, never routed or offset.
typedef DirectPayment = ({String payer, String participant, int amount});

/// A single calendar month. Include past participants even after they leave.
class MonthlyAccounts {
  MonthlyAccounts._(this.total, this.statements, this.directPayments);
  final int total;
  final Map<String, MemberStatement> statements;
  final List<DirectPayment> directPayments;

  factory MonthlyAccounts(
    DateTime month,
    Iterable<String> members,
    Iterable<Expense> expenses,
  ) {
    final entries = <String, List<StatementLine>>{
      for (final id in members) id: [],
    };
    final paidFor = <(String, String), int>{};
    var total = 0;
    for (final e in expenses) {
      if (e.date.year != month.year || e.date.month != month.month) continue;
      final next = total + e.amount;
      if (next < total) {
        throw StateError('Monthly amount exceeds supported range');
      }
      total = next;
      final shares = e.shares;
      for (final id in {e.payerId, ...shares.keys}) {
        final share = shares[id] ?? 0;
        if (id != e.payerId && share > 0) {
          final pair = (e.payerId, id);
          paidFor[pair] = (paidFor[pair] ?? 0) + share;
        }
        (entries[id] ??= []).add((
          expense: e,
          paid: id == e.payerId ? e.amount : 0,
          share: share,
        ));
      }
    }
    final statements = entries.map(
      (id, lines) => MapEntry(id, MemberStatement.fromLines(id, lines)),
    );
    return MonthlyAccounts._(
      total,
      Map.unmodifiable(statements),
      List<DirectPayment>.unmodifiable([
        for (final item in paidFor.entries)
          (payer: item.key.$1, participant: item.key.$2, amount: item.value),
      ]),
    );
  }
}
