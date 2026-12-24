import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/currency.dart';
import '../../../data/local_ledger.dart';
import '../domain/house.dart';
import '../domain/house_repository.dart';
import '../domain/invite_code.dart';

class SupabaseHouseRepository implements HouseRepository {
  SupabaseHouseRepository(this._db, this._uid, this.ledger);
  final LedgerScope ledger;

  final SupabaseClient _db;
  final String _uid;
  final _changes = StreamController<String>.broadcast();
  final _revisions =
      StreamController<({String houseId, int revision})>.broadcast();
  Stream<({String houseId, int revision})> get revisions => _revisions.stream;
  static int _sequence = 0;
  String? _activeHome;

  void dispose() {
    _changes.close();
    _revisions.close();
  }

  void _checkSession([String? expected]) {
    if (_changes.isClosed ||
        _db.auth.currentUser?.id != _uid ||
        (expected != null && expected != _uid)) {
      throw HouseFailure.accessDenied;
    }
  }

  HouseFailure _failure(Object error) => switch (error) {
    HouseFailure e => e,
    SocketException() ||
    TimeoutException() ||
    HttpException() => HouseFailure.network,
    PostgrestException(:final message, :final code) => switch (message) {
      'invalid_invite' => HouseFailure.invalidCode,
      'already_member' => HouseFailure.alreadyMember,
      'member_missing' => HouseFailure.memberMissing,
      'not_authorized' ||
      'not_a_member' ||
      'unauthorized' => HouseFailure.accessDenied,
      _ when code == '23505' => HouseFailure.alreadyMember,
      _ => HouseFailure.unknown,
    },
    _ => HouseFailure.unknown,
  };

  // Re-read under RLS on every signal, including after reconnect. Serialize
  // reads so an older response can never replace a newer membership.
  Stream<T> _watch<T>(
    String table,
    String column,
    String id,
    Future<T> Function() read, {
    Future<void> Function(T value)? persist,
  }) {
    final out = StreamController<T>();
    RealtimeChannel? channel;
    AppLifecycleListener? lifecycle;
    StreamSubscription<String>? local;
    Timer? retry;
    var running = false;
    var dirty = false;
    var stopped = false;
    var connected = false;
    var loaded = false;

    Future<void> refresh() async {
      if (stopped) return;
      dirty = true;
      if (running) return;
      running = true;
      while (dirty && !stopped) {
        dirty = false;
        retry?.cancel();
        retry = null;
        try {
          _checkSession();
          final value = await read().timeout(const Duration(seconds: 15));
          _checkSession();
          if (stopped || dirty) continue;
          await persist?.call(value);
          _checkSession();
          if (!stopped && !dirty) {
            out.add(value);
            loaded = true;
          }
        } catch (error, stack) {
          if (stopped || dirty) continue;
          final failure = _failure(error);
          if (!loaded || failure == HouseFailure.accessDenied) {
            out.addError(failure, stack);
          }
          if (failure != HouseFailure.accessDenied) {
            retry = Timer(const Duration(seconds: 15), refresh);
          }
        }
      }
      running = false;
      if (!connected && !stopped) {
        retry ??= Timer(const Duration(seconds: 30), refresh);
      }
    }

    out.onListen = () async {
      try {
        _checkSession();
        final cached = await ledger.cachedHouse();
        _checkSession();
        if (stopped) return;
        if (cached != null &&
            (table == 'membership_changes' || cached.id == id)) {
          if (table == 'membership_changes') _activeHome = cached.id;
          out.add((table == 'membership_changes' ? cached.id : cached) as T);
          loaded = true;
        }
      } on Exception {
        // Continue to the authoritative lookup when there is no usable cache.
      }
      if (stopped) return;
      local = _changes.stream
          .where((name) => name == table)
          .listen((_) => refresh());
      lifecycle = AppLifecycleListener(onResume: refresh);
      channel = _db
          .channel('house-${++_sequence}')
          .onPostgresChanges(
            event: table == 'houses'
                ? PostgresChangeEvent.update
                : PostgresChangeEvent.all,
            schema: 'public',
            table: table,
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: column,
              value: id,
            ),
            callback: (_) => refresh(),
          )
          .subscribe((status, _) {
            if (stopped) return;
            connected = status == RealtimeSubscribeStatus.subscribed;
            if (connected) {
              refresh();
            } else {
              retry ??= Timer(const Duration(seconds: 30), refresh);
            }
          });
      refresh();
    };
    out.onCancel = () async {
      stopped = true;
      retry?.cancel();
      lifecycle?.dispose();
      await local?.cancel();
      if (channel != null) await _db.removeChannel(channel!);
    };
    return out.stream;
  }

  @override
  Stream<String?> watchHouseId(String userId) => _watch<String?>(
    'membership_changes',
    'user_id',
    userId,
    () async {
      _checkSession(userId);
      final row = await _db
          .from('house_members')
          .select('house_id')
          .eq('user_id', userId)
          .isFilter('left_at', null)
          .maybeSingle();
      _checkSession(userId);
      return row?['house_id'] as String?;
    },
    persist: (home) async {
      _activeHome = home;
      await ledger.forget(except: home);
    },
  ).distinct();

  @override
  Stream<House> watchHouse(String houseId) {
    int revision = 0;
    return _watch<House>(
      'houses',
      'id',
      houseId,
      () async {
        final row = await _db
            .from('houses')
            .select(
              'id,name,currency,invite_code,owner_id,revision,billing_revision,house_members(id,user_id,name)',
            )
            .eq('id', houseId)
            .order('joined_at', referencedTable: 'house_members')
            .maybeSingle();
        if (row == null) {
          if (!_changes.isClosed) _changes.add('membership_changes');
          throw HouseFailure.accessDenied;
        }
        final members = <Member>[];
        String? me, owner;
        for (final item
            in (row['house_members'] as List).cast<Map<String, dynamic>>()) {
          final id = item['id'] as String;
          if (item['user_id'] == _uid) me = id;
          if (item['user_id'] == row['owner_id']) owner = id;
          members.add((id: id, name: item['name'] as String));
        }
        if (me == null) throw HouseFailure.accessDenied;
        _checkSession();
        revision = row['revision'] as int;
        return House(
          id: houseId,
          currentMemberId: me,
          billingRevision: row['billing_revision'] as int,
          ownerId: owner,
          name: row['name'] as String,
          inviteCode: row['invite_code'] as String,
          currency: Currency.fromCode(row['currency'] as String),
          members: members,
        );
      },
      persist: (result) async {
        if (_activeHome != houseId) throw HouseFailure.accessDenied;
        await ledger.cache(result);
        _checkSession();
        _revisions.add((houseId: houseId, revision: revision));
      },
    );
  }

  Future<void> _write(
    String rpc,
    Map<String, dynamic> params, [
    String? userId,
  ]) async {
    _checkSession(userId);
    try {
      await _db.rpc(rpc, params: params).timeout(const Duration(seconds: 20));
    } catch (error) {
      throw _failure(error);
    } finally {
      if (!_changes.isClosed) {
        _changes.add(rpc == 'remove_member' ? 'houses' : 'membership_changes');
      }
    }
  }

  @override
  Future<void> createHouse({
    required String userId,
    required String memberName,
    required String houseName,
    required Currency currency,
  }) => _write('create_house', {
    'house_name': houseName.trim(),
    'member_name': memberName.trim(),
    'currency_code': currency.code,
    'invite': newInviteCode(),
  }, userId);

  @override
  Future<void> joinHouse({
    required String userId,
    required String memberName,
    required String code,
  }) async {
    final invite = parseInviteCode(code);
    if (invite == null) throw HouseFailure.invalidCode;
    await _write('join_house', {
      'invite': invite,
      'member_name': memberName.trim(),
    }, userId);
  }

  @override
  Future<void> leaveHouse(String userId, {String? expectedHouseId}) async {
    if (expectedHouseId == null) throw HouseFailure.accessDenied;
    if (await ledger.hasPending()) throw HouseFailure.pendingExpenses;
    await _write('leave_house', {'house_id': expectedHouseId}, userId);
    _activeHome = null;
    await ledger.forget();
  }

  @override
  Future<void> removeMember(String houseId, String memberId) =>
      _write('remove_member', {'house_id': houseId, 'member_id': memberId});
}
