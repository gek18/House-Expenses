import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:house_expenses/core/currency.dart';
import 'package:house_expenses/features/auth/domain/auth_service.dart';
import 'package:house_expenses/features/auth/presentation/auth_view_model.dart';
import 'package:house_expenses/features/expenses/domain/expense.dart';
import 'package:house_expenses/features/expenses/domain/expense_repository.dart';
import 'package:house_expenses/features/expenses/presentation/expense_form_view_model.dart';
import 'package:house_expenses/features/expenses/presentation/expenses_view_model.dart';
import 'package:house_expenses/features/house/domain/house_repository.dart';
import 'package:house_expenses/features/house/presentation/house_view_model.dart';

import '../support/fake_app.dart';

class _ControlledExpenses extends FakeExpenses {
  final ready = Completer<void>();
  int writes = 0;
  bool offline = false;
  @override
  Future<void> save(String houseId, Expense e) async {
    writes++;
    if (offline) throw ExpenseFailure.network;
    await ready.future;
    await super.save(houseId, e);
  }
}

void main() {
  const scope = (houseId: 'home', userId: 'me');
  final month = expenseMonthProvider(scope);
  final actions = expenseActionsProvider(scope);
  late ProviderContainer container;
  late FakeAuthService auth;
  late FakeHouseRepository houses;
  late _ControlledExpenses expenses;
  final now = DateTime(2026, 1, 12);
  Expense bill(String payer) => Expense(
    id: 'bill',
    payerId: payer,
    description: 'food',
    amount: 1001,
    date: DateTime(2025, 12, 31),
    participantIds: ['me', 'former'],
  );

  setUp(() {
    auth = FakeAuthService();
    houses = FakeHouseRepository();
    expenses = _ControlledExpenses();
    container = ProviderContainer.test(
      overrides: [
        authServiceProvider.overrideWithValue(auth),
        houseRepositoryProvider.overrideWithValue(houses),
        expenseRepositoryProvider.overrideWithValue(expenses),
        clockProvider.overrideWithValue(() => now),
      ],
    );
  });

  test(
    'auth cancellation is silent and email retry preserves password',
    () async {
      container.listen(authViewModelProvider, (_, _) {});
      final model = container.read(authViewModelProvider.notifier);
      auth.failure = AuthFailure.cancelled;
      expect(await model.signInWithGoogle(), isFalse);
      expect(container.read(authViewModelProvider).hasError, isFalse);
      auth.failure = null;
      expect(
        await model.submitEmail(' a@b.co ', ' pass ', creating: false),
        isTrue,
      );
      expect(auth.calls.last, 'signIn a@b.co  pass ');
    },
  );

  test(
    'invalid invitations never reach the repository and valid ones normalize',
    () async {
      container.listen(houseViewModelProvider, (_, _) {});
      final model = container.read(houseViewModelProvider.notifier);
      expect(
        await model.join(userId: 'me', memberName: ' A ', code: 'x'),
        isFalse,
      );
      expect(
        container.read(houseViewModelProvider).error,
        HouseFailure.invalidCode,
      );
      expect(houses.calls, isEmpty);
      expect(
        await model.join(userId: 'me', memberName: ' A ', code: 'abcd-2345'),
        isTrue,
      );
      expect(houses.calls.single, 'join ABCD2345 as A');
      expect(await model.leave('me', 'home'), isTrue);
      expect(houses.calls.last, 'leave home');
    },
  );

  test('month navigation is bounded and scoped per house and user', () {
    final model = container.read(month.notifier);
    model.next();
    expect(container.read(month), DateTime(2026));
    model.previous();
    expect(container.read(month), DateTime(2025, 12));
    expect(
      container.read(expenseMonthProvider((houseId: 'other', userId: 'me'))),
      DateTime(2026),
    );
    expect(
      container.read(expenseMonthProvider((houseId: 'home', userId: 'other'))),
      DateTime(2026),
    );
    model.show(DateTime(1900));
    model.previous();
    expect(container.read(month), DateTime(1900));
  });

  test(
    'edits preserve former participants and immutable preview snapshots',
    () {
      final draft = expenseFormProvider(
        ExpenseFormArgs(
          payerId: 'me',
          currency: Currency.kuwait,
          today: now,
          members: ['me', 'new'],
          original: bill('me'),
        ),
      );
      final model = container.read(draft.notifier);
      expect(container.read(draft).selected, {'me', 'former'});
      expect(
        () => container.read(draft).selected.clear(),
        throwsUnsupportedError,
      );
      final preview = model.preview('١٫٠٠١', ' food ')!;
      expect(preview.description, 'food');
      expect(preview.id, 'bill');
      expect(preview.amount, 1001);
      expect(preview.reimbursable, preview.shares['former']);
      model.toggleAll();
      model.toggleAll();
      expect(model.preview('1', 'food'), isNull);
      model.select('new', true);
      model.selectDate(now);
      expect(model.preview('1', 'food')!.date, now);
      expect(preview.participantIds, ['former', 'me']);
      expect(preview.date, DateTime(2025, 12, 31));
    },
  );

  test('no write or removal for another recorder', () async {
    container.listen(actions, (_, _) {});
    final model = container.read(actions.notifier);
    final other = bill('other');
    expenses.items.add(other);
    expect(await model.save(other), isFalse);
    expect(await model.remove(other), isFalse);
    expect(container.read(actions).error, ExpenseFailure.notOwner);
    expect(expenses.items.single, other);
    expect(expenses.writes, 0);
  });

  test(
    'failure keeps month, retry serializes writes and selects saved month',
    () async {
      container.listen(actions, (_, _) {});
      container.listen(month, (_, _) {});
      final model = container.read(actions.notifier);
      final mine = bill('me');
      expenses.offline = true;
      expect(await model.save(mine), isFalse);
      expect(container.read(actions).error, ExpenseFailure.network);
      expect(container.read(month), DateTime(2026));
      expenses.offline = false;
      final pending = model.save(mine);
      expect(container.read(actions).isLoading, isTrue);
      expect(await model.save(mine), isFalse);
      expect(await model.remove(mine), isFalse);
      expenses.ready.complete();
      expect(await pending, isTrue);
      expect(expenses.writes, 2);
      expect(container.read(actions).hasError, isFalse);
      expect(container.read(month), DateTime(2025, 12));
      expect(await model.remove(mine), isTrue);
      expect(expenses.items, isEmpty);
    },
  );
}
