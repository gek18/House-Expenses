import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:house_expenses/app.dart';
import 'package:house_expenses/features/expenses/presentation/expenses_view_model.dart';
import 'package:house_expenses/features/expenses/domain/expense.dart';
import 'package:house_expenses/features/expenses/domain/expense_repository.dart';
import 'package:house_expenses/core/currency.dart';
import 'package:house_expenses/features/auth/domain/auth_service.dart';
import 'package:house_expenses/features/auth/presentation/auth_view_model.dart';
import 'package:house_expenses/features/house/domain/house.dart';
import 'package:house_expenses/features/house/domain/house_repository.dart';
import 'package:house_expenses/features/house/presentation/house_view_model.dart';

const AppUser emailUser = (
  id: '1',
  email: 'a@example.com',
  method: SignInMethod.email,
  verified: true,
);

class FakeAuthService implements AuthService {
  FakeAuthService([this._user]);

  AppUser? _user;
  AuthFailure? failure;
  final calls = <String>[];
  final _changes = StreamController<AppUser?>.broadcast();

  @override
  Stream<AppUser?> get user async* {
    yield _user;
    yield* _changes.stream;
  }

  Future<void> _do(String call, {AppUser? result, bool changes = true}) async {
    calls.add(call);
    if (failure case final f?) throw f;
    if (changes) _changes.add(_user = result);
  }

  @override
  Future<void> signInWithEmail(String email, String password) =>
      _do('signIn $email $password', result: emailUser);
  @override
  Future<void> createAccount(String email, String password) =>
      _do('create $email $password', result: (
        id: emailUser.id,
        email: email,
        method: SignInMethod.email,
        verified: false,
      ));
  @override
  Future<void> sendVerification() => _do('resend', changes: false);
  @override
  Future<void> refreshSession() async {}
  @override
  Future<void> sendPasswordReset(String email) =>
      _do('reset $email', changes: false);
  @override
  Future<void> signInWithGoogle() => _do('google', result: emailUser);
  @override
  Future<void> signInWithApple() => _do('apple', result: emailUser);
  @override
  Future<void> signOut() => _do('signOut');
  @override
  Future<void> deleteAccount({String? password}) => _do('delete $password');
}

class FakeHouseRepository implements HouseRepository {
  House? house;
  HouseFailure? failure;
  final calls = <String>[];
  final _changes = StreamController<House?>.broadcast();

  Future<void> _do(String call, House? result) async {
    calls.add(call);
    if (failure case final f?) throw f;
    _changes.add(house = result);
  }

  @override
  Stream<String?> watchHouseId(String userId) async* {
    yield house?.id;
    yield* _changes.stream.map((house) => house?.id);
  }

  @override
  Stream<House> watchHouse(String houseId) => Stream.value(house!);

  @override
  Future<void> createHouse({
    required String userId,
    required String memberName,
    required String houseName,
    required Currency currency,
  }) => _do(
    'create $houseName as $memberName',
    House(
      id: 'h',
      name: houseName,
      ownerId: userId,
      currency: currency,
      inviteCode: 'ABCD2345',
      members: [(id: userId, name: memberName)],
    ),
  );

  @override
  Future<void> joinHouse({
    required String userId,
    required String memberName,
    required String code,
  }) => _do(
    'join $code as $memberName',
    House(
      id: 'h',
      name: 'بيت الطلاب',
      inviteCode: code,
      members: [(id: 'other', name: 'أحمد'), (id: userId, name: memberName)],
    ),
  );

  @override
  Future<void> leaveHouse(String userId, {String? expectedHouseId}) =>
      _do('leave $expectedHouseId', null);

  @override
  Future<void> removeMember(String houseId, String memberId) {
    final current = house!;
    return _do(
      'remove $memberId from $houseId',
      House(
        id: current.id,
        ownerId: current.ownerId,
        name: current.name,
        currency: current.currency,
        inviteCode: current.inviteCode,
        members: current.members.where((m) => m.id != memberId).toList(),
      ),
    );
  }
}

class FakeExpenses implements ExpenseRepository {
  final items = <Expense>[];
  final changes = StreamController<void>.broadcast();
  @override
  Stream<List<Expense>> watchMonth(String houseId, DateTime month) async* {
    List<Expense> current() => items
        .where((e) => e.date.year == month.year && e.date.month == month.month)
        .toList();
    yield current();
    yield* changes.stream.map((_) => current());
  }

  @override
  Future<void> save(String houseId, Expense e) async {
    items.removeWhere((i) => i.id == e.id);
    items.add(
      Expense(
        id: e.id.isEmpty ? 'new' : e.id,
        description: e.description,
        payerId: e.payerId,
        amount: e.amount,
        date: e.date,
        participantIds: e.participantIds,
      ),
    );
    changes.add(null);
  }

  @override
  Future<void> remove(String houseId, String id, {int expectedVersion = 0}) async {
    items.removeWhere((e) => e.id == id);
    changes.add(null);
  }
}

Future<void> pumpApp(
  WidgetTester tester,
  FakeAuthService auth, [
  FakeHouseRepository? houses,
  FakeExpenses? expenses,
]) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authServiceProvider.overrideWithValue(auth),
        expenseRepositoryProvider.overrideWithValue(expenses ?? FakeExpenses()),
        houseRepositoryProvider.overrideWithValue(
          houses ?? FakeHouseRepository(),
        ),
      ],
      child: const HouseExpensesApp(),
    ),
  );
  await tester.pumpAndSettle();
}
