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
  }) : lines = List<StatementLine>.unmodifiable(
         _linesFor(memberId, expenses, year, month),
       );

  static Iterable<StatementLine> _linesFor(
    String id,
    Iterable<Expense> expenses,
    int year,
    int month,
  ) sync* {
    for (final expense in expenses) {
      if (expense.date.year != year || expense.date.month != month) continue;
      final share = expense.shareOf(id);
      final paid = expense.payerId == id ? expense.amount : 0;
      if (paid > 0 || share != null) {
        yield (expense: expense, paid: paid, share: share ?? 0);
      }
    }
  }

  MemberStatement.fromLines(this.memberId, Iterable<StatementLine> entries)
    : lines = List.unmodifiable(entries);

  final String memberId;
  final List<StatementLine> lines;

  late final int paid = lines.fold<int>(0, (sum, line) => sum + line.paid);
  late final int share = lines.fold<int>(0, (sum, line) => sum + line.share);

  // A resident's own part of a bill they paid is never owed to anyone.
  late final int _ownPart = lines.fold<int>(
    0,
    (sum, line) => sum + (line.expense.payerId == memberId ? line.share : 0),
  );

  int get receivable => paid - _ownPart;
  int get payable => share - _ownPart;

  /// Positive: the others owe this person. Negative: this person owes.
  int get balance => paid - share;
}
