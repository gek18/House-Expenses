import 'expense.dart';

/// One expense as it affects one person.
typedef StatementLine = ({Expense expense, int paid, int share});

/// One person's account for one month, kept expense by expense.
class MemberStatement {
  MemberStatement(
    this.memberId,
    Iterable<Expense> expenses, {
    required int year,
    required int month,
  }) : lines = List<StatementLine>.unmodifiable([
         for (final e in expenses)
           if (e.date.year == year &&
               e.date.month == month &&
               (e.payerId == memberId || e.participantIds.contains(memberId)))
             (
               expense: e,
               paid: e.payerId == memberId ? e.amount : 0,
               share: e.shares[memberId] ?? 0,
             ),
       ]);

  MemberStatement.fromLines(this.memberId, Iterable<StatementLine> entries)
    : lines = List.unmodifiable(entries);

  final String memberId;
  final List<StatementLine> lines;

  late final int paid = lines.fold<int>(0, (sum, line) => sum + line.paid);
  late final int share = lines.fold<int>(0, (sum, line) => sum + line.share);

  /// Positive: the others owe this person. Negative: this person owes.
  int get balance => paid - share;
}
