import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../../../data/local_ledger.dart';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../domain/expense.dart';
import '../domain/expense_repository.dart';

typedef _Json = Map<String, dynamic>;

class SupabaseExpenseRepository implements ExpenseRepository, OfflineExpenses {
  SupabaseExpenseRepository(this._db, this._uid, this._revisions, this._store) {
    _subscription = _revisions.listen((event) {
      if (event.houseId == _home &&
          (_paused || event.revision != _lastRevision)) {
        _lastRevision = event.revision;
        retry(event.houseId);
      }
    });
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (_home case final home?) retry(home);
      },
    );
  }

  final SupabaseClient _db;
  final String _uid;
  final Stream<({String houseId, int revision})> _revisions;
  final LedgerScope _store;
  late final StreamSubscription<({String houseId, int revision})> _subscription;
  late final AppLifecycleListener _lifecycle;
  final _errors = StreamController<bool>.broadcast();
  Timer? _timer;
  String? _home;
  int? _lastRevision;
  bool _paused = false, _running = false, _requested = false;

  void dispose() {
    _timer?.cancel();
    _subscription.cancel();
    _lifecycle.dispose();
    _errors.close();
  }

  void _checkSession() {
    if (_errors.isClosed || _uid.isEmpty || _db.auth.currentUser?.id != _uid) {
      throw ExpenseFailure.forbidden;
    }
  }

  static String _day(DateTime value) => DateTime.utc(
    value.year,
    value.month,
    value.day,
  ).toIso8601String().split('T').first;

  Future<dynamic> _rpc(String name, _Json params) async {
    _checkSession();
    try {
      final result = await _db
          .rpc(name, params: params)
          .timeout(const Duration(seconds: 20));
      _checkSession();
      return result;
    } on PostgrestException catch (error) {
      throw expenseFailureFromCode(error.message, code: error.code);
    } on ExpenseFailure {
      rethrow;
    } on Exception catch (error) {
      throw switch (error) {
        SocketException() ||
        TimeoutException() ||
        HttpException() => ExpenseFailure.network,
        AuthException() => ExpenseFailure.forbidden,
        _ => ExpenseFailure.unknown,
      };
    }
  }

  static Expense decodeExpense(Map<String, dynamic> row) {
    try {
      return _decode(row);
    } on TypeError {
      throw ExpenseFailure.invalidData;
    } on ArgumentError {
      throw ExpenseFailure.invalidData;
    } on FormatException {
      throw ExpenseFailure.invalidData;
    }
  }

  static Expense _decode(_Json row) {
    final shares = row['shares'] as _Json;
    final expense = Expense(
      id: row['id'] as String,
      version: row['version'] as int,
      amount: row['amount'] as int,
      description: row['description'] as String,
      date: DateTime.parse(row['day'] as String),
      payerId: row['payer_id'] as String,
      participantIds: shares.keys,
    );
    // Never display a settlement that differs from the committed split.
    if (_day(expense.date) != row['day'] ||
        expense.version < 1 ||
        expense.shares.entries.any(
          (entry) => shares[entry.key] != entry.value,
        )) {
      throw ExpenseFailure.invalidData;
    }
    return expense;
  }

  void _activate(String home) {
    if (_home == home) return;
    _lastRevision = null;
    _home = home;
    retry(home);
  }

  @override
  Stream<List<Expense>> watchMonth(String houseId, DateTime month) {
    _activate(houseId);
    return _store.month(houseId, month);
  }

  @override
  Stream<SyncStatus> status(String home) {
    _activate(home);
    final out = StreamController<SyncStatus>();
    SyncStatus? latest;
    void emit() {
      if (latest case final s?) {
        out.add(
          SyncStatus(
            ready: s.ready,
            pending: s.pending,
            conflicts: s.conflicts,
            paused: _paused,
          ),
        );
      }
    }

    late final StreamSubscription<SyncStatus> data;
    late final StreamSubscription<bool> errors;
    out.onListen = () {
      data = _store.status(home).listen((s) {
        latest = s;
        emit();
      }, onError: out.addError);
      errors = _errors.stream.listen((_) => emit());
    };
    out.onCancel = () async {
      await data.cancel();
      await errors.cancel();
    };
    return out.stream;
  }

  @override
  Future<void> discard(String home, String id) async {
    _checkSession();
    await _store.discard(home, id);
    retry(home);
  }

  @override
  void retry(String home) {
    if (_errors.isClosed || home != _home) return;
    _requested = true;
    if (!_running) unawaited(_sync());
  }

  Future<void> _sync() async {
    _running = true;
    _timer?.cancel();
    try {
      while (_requested && !_errors.isClosed) {
        final home = _home!;
        _requested = false;
        try {
          _checkSession();
          final scope = await _store.position(home);
          if (scope == null) {
            // A cached home can be replaced while its membership is refreshed.
            // Never push without a confirmed local member and cursor.
            if (home != _home || _errors.isClosed) continue;
            throw ExpenseFailure.forbidden;
          }
          while (home == _home) {
            final item = await _store.first(home);
            if (item == null) break;
            final e = item.value;
            try {
              final result = await _rpc('apply_expense', {
                'home': home,
                'resident': scope.member,
                'operation': item.operation,
                'bill': e.id,
                'expected': e.version - 1,
                'removing': item.remove,
                'total': item.remove ? null : e.amount,
                'label': item.remove ? null : e.description,
                'spent': item.remove ? null : _day(e.date),
                'people': item.remove ? null : e.participantIds,
              });
              if (result != e.version) throw ExpenseFailure.conflict;
              await _store.mark(home, item, blocked: false);
            } on ExpenseFailure catch (failure) {
              if (!const {
                ExpenseFailure.conflict,
                ExpenseFailure.missing,
                ExpenseFailure.invalidData,
                ExpenseFailure.notOwner,
              }.contains(failure)) {
                rethrow;
              }
              await _store.mark(home, item, blocked: true);
            }
          }
          var cursor = scope.cursor;
          while (home == _home) {
            final result = await _rpc('sync_expenses', {
              'home': home,
              'resident': scope.member,
              'since_id': cursor,
            });
            final rows = (result as List).cast<_Json>();
            final changes = <Change>[
              for (final r in rows)
                (
                  cursor: r['cursor'] as int,
                  id: r['id'] as String,
                  value: r['deleted'] == true ? null : decodeExpense(r),
                  created: (r['created'] as int?) ?? 0,
                ),
            ];
            final last = rows.length < 200;
            await _store.apply(home, cursor, changes, last);
            if (last) break;
            cursor = changes.last.cursor;
          }
          if (_paused && !_errors.isClosed && _home == home) {
            _paused = false;
            _errors.add(false);
          }
        } catch (_) {
          if (_errors.isClosed || _home != home) continue;
          _paused = true;
          _errors.add(true);
          if (!_requested) {
            _timer = Timer(const Duration(seconds: 20), () => retry(home));
          }
        }
      }
    } finally {
      _running = false;
    }
  }

  @override
  Future<void> save(String houseId, Expense expense) async {
    _checkSession();
    final create = expense.id.isEmpty;
    if (create ? expense.version != 0 : expense.version < 1) {
      throw ExpenseFailure.conflict;
    }
    final id = create ? expense.creationId ?? const Uuid().v4() : expense.id;
    await _store.enqueue(houseId, id, expense.version, expense);
    retry(houseId);
  }

  @override
  Future<void> remove(
    String houseId,
    String id, {
    int expectedVersion = 0,
  }) async {
    _checkSession();
    if (expectedVersion < 1) throw ExpenseFailure.conflict;
    await _store.enqueue(houseId, id, expectedVersion, null);
    retry(houseId);
  }
}

ExpenseFailure expenseFailureFromCode(String message, {String? code}) =>
    switch (message) {
      'not_the_author' => ExpenseFailure.notOwner,
      'not_a_member' || 'unauthorized' => ExpenseFailure.forbidden,
      'expense_missing' => ExpenseFailure.missing,
      'expense_conflict' || 'invalid_version' => ExpenseFailure.conflict,
      'invalid_participants' || 'future_day' => ExpenseFailure.invalidData,
      _ when code == '42501' => ExpenseFailure.forbidden,
      _ when code == '23514' => ExpenseFailure.invalidData,
      _ when code == '23505' => ExpenseFailure.conflict,
      _ when code == '57014' => ExpenseFailure.network,
      _ => ExpenseFailure.unknown,
    };
