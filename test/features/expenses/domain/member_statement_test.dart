import 'package:flutter_test/flutter_test.dart';
import 'package:house_expenses/features/expenses/domain/expense.dart';
import 'package:house_expenses/features/expenses/domain/member_statement.dart';

const house = ['ahmad', 'sami', 'wisam'];

Expense expense(
  String payer,
  int amount,
  List<String> people, {
  int month = 1,
}) => Expense(
  id: '$payer-$amount',
  description: 'test',
  payerId: payer,
  amount: amount,
  date: DateTime(2026, month, 15),
  participantIds: people,
);

Map<String, int> balances(List<Expense> expenses) => {
  for (final m in house)
    m: MemberStatement(m, expenses, year: 2026, month: 1).balance,
};

void main() {
  test('whole-house expenses stay separate lines per person', () {
    final expenses = [
      expense('wisam', 1500, house),
      expense('ahmad', 1800, house),
    ];
    final wisam = MemberStatement('wisam', expenses, year: 2026, month: 1);

    expect(wisam.lines.map((l) => (l.paid, l.share)), [(1500, 500), (0, 600)]);
    expect(balances(expenses), {'wisam': 400, 'ahmad': 700, 'sami': -1100});
  });

  test('split between two people leaves the third out', () {
    expect(
      balances([
        expense('wisam', 500, ['wisam', 'ahmad']),
      ]),
      {'wisam': 250, 'ahmad': -250, 'sami': 0},
    );
  });

  test('paid entirely on behalf of someone else', () {
    expect(
      balances([
        expense('wisam', 500, ['ahmad']),
      ]),
      {'wisam': 500, 'ahmad': -500, 'sami': 0},
    );
  });

  test('an uneven split loses nothing', () {
    final e = expense('wisam', 1000, house);
    expect(e.shares.values, [334, 333, 333]);
    expect(balances([e]).values.reduce((a, b) => a + b), 0);
  });

  test('other months are excluded', () {
    expect(balances([expense('wisam', 900, house, month: 2)]).values, [
      0,
      0,
      0,
    ]);
  });

  test('rejects an expense with no amount or nobody to share it', () {
    expect(() => expense('wisam', 0, house), throwsArgumentError);
    expect(() => expense('wisam', 500, []), throwsArgumentError);
  });
}
