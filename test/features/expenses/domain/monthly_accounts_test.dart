import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:house_expenses/features/expenses/domain/expense.dart';
import 'package:house_expenses/features/expenses/domain/member_statement.dart';
import 'package:house_expenses/features/expenses/domain/monthly_accounts.dart';

final month = DateTime(2026, 1);
Expense bill(
  String payer,
  int amount,
  List<String> participants, {
  DateTime? day,
}) => Expense(
  id: '$payer-$amount',
  description: 'test',
  amount: amount,
  payerId: payer,
  date: day ?? month,
  participantIds: participants,
);

void main() {
  test('a three-way cycle preserves each debt including the zero-net member', () {
    const ids = ['أحمد', 'وسام', 'مصطفى'];
    final bills = [
      bill('أحمد', 1000, ['وسام']),
      bill('وسام', 500, ['مصطفى']),
      bill('مصطفى', 500, ['أحمد']),
    ];
    final report = MonthlyAccounts(month, ids, bills);
    expect(report.directPayments, [
      (payer: 'أحمد', participant: 'وسام', amount: 1000),
      (payer: 'وسام', participant: 'مصطفى', amount: 500),
      (payer: 'مصطفى', participant: 'أحمد', amount: 500),
    ]);
    for (final (id, credit, debt) in [
      ('أحمد', 1000, 500),
      ('وسام', 500, 1000),
      ('مصطفى', 500, 500),
    ]) {
      for (final statement in [
        report.statements[id]!,
        MemberStatement(id, bills, year: month.year, month: month.month),
      ]) {
        expect(statement.receivable, credit);
        expect(statement.payable, debt);
      }
    }
  });

  test('replacing deleted IDs preserves the rounding position and balances', () {
    MonthlyAccounts ledger(String id) => MonthlyAccounts(month, ['b', 'c'], [
      bill(id, 1000, [id, 'b', 'c']),
      bill('c', 101, [id, 'b']),
    ]);
    final before = ledger('a');
    final after = ledger('former:random');
    for (final id in ['b', 'c']) {
      final original = before.statements[id]!;
      final updated = after.statements[id]!;
      expect(updated.paid, original.paid);
      expect(updated.share, original.share);
      expect(updated.balance, original.balance);
    }
    expect(after.total, before.total);
  });

  test(
    'separate expenses and independent months even over a year boundary',
    () {
      const ids = ['a', 'b', 'c'];
      final bills = [
        bill('a', 1500, ids),
        bill('b', 1800, ids),
        bill('c', 500, ['a'], day: DateTime(2025, 12, 31)),
        bill('b', 5, ['c'], day: DateTime(2025, 1)),
      ];
      final report = MonthlyAccounts(month, ids, bills);
      expect(report.total, 3300);
      expect(report.statements['a']!.paid, 1500);
      expect(report.statements['a']!.share, 1100);
      expect(report.statements['a']!.lines.length, 2);
      expect(
        report.directPayments,
        unorderedEquals([
          (payer: 'a', participant: 'b', amount: 500),
          (payer: 'a', participant: 'c', amount: 500),
          (payer: 'b', participant: 'a', amount: 600),
          (payer: 'b', participant: 'c', amount: 600),
        ]),
      );
      expect(
        MonthlyAccounts(DateTime(2026, 2), ids, bills).directPayments,
        isEmpty,
      );
    },
  );

  test('departure, new member, uneven shares and payment for others', () {
    final items = [
      bill('gone', 1001, ['a', 'b']),
      bill('b', 501, ['a']),
    ];
    final report = MonthlyAccounts(month, ['a', 'b', 'new'], items);
    expect(report.statements['new']!.balance, 0);
    expect(report.statements['gone']!.balance, 1001);
    expect(report.statements['a']!.balance, -1002);
    expect(report.statements['b']!.balance, 1);
    for (final s in report.statements.values) {
      expect(
        s.lines,
        MemberStatement(s.memberId, items, year: 2026, month: 1).lines,
      );
    }
    expect(
      report.directPayments,
      unorderedEquals([
        (payer: 'gone', participant: 'a', amount: 501),
        (payer: 'gone', participant: 'b', amount: 500),
        (payer: 'b', participant: 'a', amount: 501),
      ]),
    );
  });

  test(
    'a chain stays between the original residents even with zero net balance',
    () {
      final report = MonthlyAccounts(
        month,
        ['a', 'b', 'c'],
        [
          bill('b', 500, ['a']),
          bill('c', 500, ['b']),
        ],
      );
      expect(report.statements['b']!.balance, 0);
      expect(report.directPayments, [
        (payer: 'b', participant: 'a', amount: 500),
        (payer: 'c', participant: 'b', amount: 500),
      ]);
    },
  );

  test(
    'opposite directions remain visible and only identical directions add up',
    () {
      final report = MonthlyAccounts(
        month,
        ['a', 'b'],
        [
          bill('b', 20, ['a']),
          bill('b', 30, ['a']),
          bill('a', 50, ['b']),
          bill('a', 1, ['a', 'b']),
        ],
      );
      expect(report.directPayments, [
        (payer: 'b', participant: 'a', amount: 50),
        (payer: 'a', participant: 'b', amount: 50),
      ]);
      expect(report.statements['a']!.lines.length, 4);
      expect(report.statements['a']!.balance, 0);
    },
  );

  test('direct amounts reconcile with every resident across random splits', () {
    final rng = Random(539);
    for (final count in [2, 3, 7, 10, 15, 16, 40]) {
      final ids = List.generate(count, (i) => 'r$i');
      final bills = List.generate(
        60,
        (_) => bill(
          ids[rng.nextInt(count)],
          rng.nextInt(200001) + 1,
          (ids.toList()..shuffle(rng)).take(1 + rng.nextInt(count)).toList(),
        ),
      );
      final report = MonthlyAccounts(month, ids, bills);
      final balances = {for (final id in ids) id: 0};
      for (final item in report.directPayments) {
        expect(item.payer, isNot(item.participant));
        expect(item.amount, greaterThan(0));
        balances[item.payer] = balances[item.payer]! + item.amount;
        balances[item.participant] = balances[item.participant]! - item.amount;
      }
      for (final id in ids) {
        final statement = report.statements[id]!;
        expect(statement.receivable - statement.payable, statement.balance);
        expect(
          balances[id],
          MemberStatement(id, bills, year: 2026, month: 1).balance,
        );
      }
    }
  });
}
