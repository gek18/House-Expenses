import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show Provider;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../core/currency.dart';
import '../features/expenses/domain/expense.dart';
import '../features/expenses/domain/expense_repository.dart';
import '../features/house/domain/house.dart';
import '../services/supabase_client.dart' show localIntegration;

typedef Json = Map<String, dynamic>;
typedef Change = ({int cursor, String id, Expense? value, int created});
typedef Pending = ({String operation, Expense value, bool remove});

// Dependencies for Drift's custom SQL watches. No generated files required.
class _Source extends ResultSetImplementation<_Source, Json> {
  _Source(this.attachedDatabase, this.entityName);
  @override
  final GeneratedDatabase attachedDatabase;
  @override
  final String entityName;
  @override
  _Source get asDslTable => this;
  @override
  List<GeneratedColumn> get $columns => const [];
  @override
  Map<String, GeneratedColumn> get columnsByName => const {};
  @override
  Json map(Json data, {String? tablePrefix}) => data;
}

class _Database extends GeneratedDatabase {
  _Database()
    : super(
        LazyDatabase(() async {
          final dir = await getApplicationSupportDirectory();
          const name = localIntegration ? 'sajelha-local.sqlite' : 'sajelha.sqlite';
          return NativeDatabase.createInBackground(
            File('${dir.path}/$name'),
            setup: (db) {
              db.execute('PRAGMA journal_mode=WAL');
              db.execute('PRAGMA foreign_keys=ON');
              db.execute('PRAGMA synchronous=FULL');
              db.execute('PRAGMA busy_timeout=5000');
            },
          );
        }),
      );
  @override
  int get schemaVersion => 2;
  Future<void> _createAlerts() =>
      customStatement('''CREATE TABLE alert_preferences(
    uid TEXT PRIMARY KEY, enabled TEXT NOT NULL CHECK(json_valid(enabled) AND json_type(enabled)='array')
  ) STRICT''');
  @override
  Iterable<TableInfo> get allTables => const [];
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (_, from, to) async {
      if (from < 2) await _createAlerts();
    },
    onCreate: (_) async {
      await customStatement('''CREATE TABLE homes(
      uid TEXT PRIMARY KEY, home TEXT NOT NULL, member TEXT NOT NULL,
      info TEXT NOT NULL CHECK(json_valid(info)),
      cursor INTEGER NOT NULL DEFAULT 0 CHECK(cursor>=0),
      ready INTEGER NOT NULL DEFAULT 0 CHECK(ready IN (0,1)),
      UNIQUE(uid,home)) STRICT''');
      // Base rows and ordered local overlays share a shape. Only server rows
      // have an empty operation. Each pending write owns its original version.
      await customStatement(
        '''CREATE TABLE bills(
      uid TEXT NOT NULL, home TEXT NOT NULL, id TEXT NOT NULL,
      operation TEXT NOT NULL, version INTEGER NOT NULL CHECK(version>0),
      payer TEXT NOT NULL, amount INTEGER NOT NULL CHECK(amount BETWEEN 1 AND 999999999999999),
      day INTEGER NOT NULL, label TEXT NOT NULL CHECK(length(label) BETWEEN 1 AND 100),
      people TEXT NOT NULL CHECK(json_valid(people) AND json_array_length(people)>0),
      created INTEGER NOT NULL, removed INTEGER NOT NULL CHECK(removed IN (0,1)),
      state TEXT NOT NULL CHECK(state IN ('base','queued','sent','blocked')),
      CHECK((operation='')=(state='base')), CHECK(state!='base' OR removed=0),
      PRIMARY KEY(uid,home,id,operation),
      FOREIGN KEY(uid,home) REFERENCES homes(uid,home) ON DELETE CASCADE) STRICT''',
      );
      await customStatement(
        'CREATE INDEX by_month ON bills(uid,home,day DESC,created DESC)',
      );
      await customStatement('CREATE INDEX by_queue ON bills(uid,home,state)');
      await customStatement(
        "CREATE UNIQUE INDEX by_version ON bills(uid,home,id,version) WHERE operation!=''",
      );
      await _createAlerts();
    },
  );
}

int _day(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/
    Duration.millisecondsPerDay;
Expense _expense(Json r) {
  final d = DateTime.fromMillisecondsSinceEpoch(
    r['day'] * Duration.millisecondsPerDay,
    isUtc: true,
  );
  return Expense(
    id: r['id'],
    version: r['version'],
    payerId: r['payer'],
    amount: r['amount'],
    description: r['label'],
    date: DateTime(d.year, d.month, d.day),
    participantIds: (jsonDecode(r['people']) as List).cast<String>(),
  );
}

final ledgerProvider = Provider<LocalLedger>((ref) {
  final ledger = LocalLedger();
  ref.onDispose(ledger.close);
  return ledger;
});

class LocalLedger {
  final _db = _Database();
  Future<void> close() => _db.close();
  LedgerScope account(String uid) => LedgerScope._(_db, uid);
}

class LedgerScope {
  LedgerScope._(this._db, this.uid);
  final _Database _db;
  final String uid;
  Future<List<String>?> alertPreferences() async {
    final row = await _db
        .customSelect(
          'SELECT enabled FROM alert_preferences WHERE uid=?',
          variables: [Variable.withString(uid)],
        )
        .getSingleOrNull();
    return row == null
        ? null
        : (jsonDecode(row.read<String>('enabled')) as List).cast<String>();
  }

  Future<void> setAlertPreferences(List<String>? values) =>
      _db.transaction(() async {
        if (values == null) {
          await _db.customStatement(
            'DELETE FROM alert_preferences WHERE uid=?',
            [uid],
          );
        } else {
          await _db.customStatement(
            'INSERT OR REPLACE INTO alert_preferences(uid,enabled) VALUES(?,?)',
            [uid, jsonEncode(values)],
          );
        }
      });
  void _changed() => _db.notifyUpdates({
    const TableUpdate('bills'),
    const TableUpdate('homes'),
  });
  Selectable<QueryRow> _query(String sql, [List<Object> args = const []]) =>
      _db.customSelect(
        sql,
        variables: [
          Variable.withString(uid),
          for (final a in args)
            if (a is int)
              Variable.withInt(a)
            else
              Variable.withString(a as String),
        ],
        readsFrom: {_Source(_db, 'homes'), _Source(_db, 'bills')},
      );

  Future<House?> cachedHouse() async {
    final r = await _query('SELECT * FROM homes WHERE uid=?').getSingleOrNull();
    if (r == null) return null;
    final info = jsonDecode(r.data['info']);
    return House(
      id: r.data['home'],
      currentMemberId: r.data['member'],
      billingRevision: (info['billingRevision'] as int?) ?? 0,
      ownerId: info['owner'],
      name: info['name'],
      inviteCode: info['invite'],
      currency: Currency.fromCode(info['currency']),
      members: [
        for (final m in info['members'])
          (id: m['id'] as String, name: m['name'] as String),
      ],
    );
  }

  Future<void> forget({String? except}) => _db.transaction(() async {
    final count = await _db.customUpdate(
      'DELETE FROM homes WHERE uid=? AND home IS NOT ?',
      variables: [Variable.withString(uid), Variable<String>(except)],
    );
    if (count != 0) _changed();
  });

  Future<void> cache(House house) => _db.transaction(() async {
    final info = jsonEncode({
      'name': house.name,
      'invite': house.inviteCode,
      'owner': house.ownerId,
      'billingRevision': house.billingRevision,
      'currency': house.currency.code,
      'members': [
        for (final m in house.members) {'id': m.id, 'name': m.name},
      ],
    });
    await _db.customStatement(
      'DELETE FROM homes WHERE uid=? AND (home!=? OR member!=?)',
      [uid, house.id, house.currentMemberId],
    );
    final count = await _db.customUpdate(
      '''INSERT INTO homes(uid,home,member,info) VALUES(?,?,?,?)
      ON CONFLICT(uid) DO UPDATE SET info=excluded.info WHERE homes.info!=excluded.info''',
      variables: [
        Variable.withString(uid),
        Variable.withString(house.id),
        Variable.withString(house.currentMemberId!),
        Variable.withString(info),
      ],
    );
    if (count != 0) _db.notifyUpdates({const TableUpdate('homes')});
  });

  Future<({String member, int cursor})?> position(String home) async {
    final row = await _query(
      'SELECT member,cursor FROM homes WHERE uid=? AND home=?',
      [home],
    ).getSingleOrNull();
    return row == null
        ? null
        : (member: row.read<String>('member'), cursor: row.read<int>('cursor'));
  }

  // A newer pending edit shadows the base even when moved to another month.
  static const _visible = """b.state!='blocked' AND NOT EXISTS (
    SELECT 1 FROM bills x WHERE x.uid=b.uid AND x.home=b.home AND x.id=b.id
      AND x.state IN ('queued','sent') AND (b.state='base' OR x.version>b.version))""";

  Stream<List<Expense>> month(String home, DateTime m) =>
      _query(
            '''
    SELECT b.* FROM homes h LEFT JOIN bills b ON b.uid=h.uid AND b.home=h.home
      AND b.day>=?3 AND b.day<?4 AND b.removed=0 AND $_visible
    WHERE h.uid=?1 AND h.home=?2 AND h.ready=1 ORDER BY b.day DESC,b.created DESC,b.id''',
            [
              home,
              _day(DateTime.utc(m.year, m.month)),
              _day(DateTime.utc(m.year, m.month + 1)),
            ],
          )
          .watch()
          .where((rows) => rows.isNotEmpty)
          .map(
            (rows) => List<Expense>.unmodifiable(
              rows
                  .where((r) => r.data['id'] != null)
                  .map((r) => _expense(r.data)),
            ),
          );

  Future<void> _insert(
    String home,
    Expense e,
    String op,
    int created,
    bool removed,
  ) => _db.customStatement(
    'INSERT INTO bills VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)',
    [
      uid,
      home,
      e.id,
      op,
      e.version,
      e.payerId,
      e.amount,
      _day(e.date),
      e.description,
      jsonEncode(e.participantIds),
      created,
      removed ? 1 : 0,
      op.isEmpty ? 'base' : 'queued',
    ],
  );

  Future<void> enqueue(String home, String id, int expected, Expense? next) =>
      _db.transaction(() async {
        final scope = await position(home);
        if (scope == null) throw ExpenseFailure.forbidden;
        final current = await _query(
          'SELECT * FROM bills b WHERE uid=? AND home=? AND id=? AND $_visible',
          [home, id],
        ).getSingleOrNull();
        if ((current?.data['version'] ?? 0) != expected ||
            current?.data['removed'] == 1 ||
            (current == null && next == null)) {
          throw ExpenseFailure.conflict;
        }
        final e = next ?? _expense(current!.data);
        if (e.payerId != scope.member ||
            (current != null && current.data['payer'] != scope.member)) {
          throw ExpenseFailure.notOwner;
        }
        if (await _query(
              "SELECT 1 FROM bills WHERE uid=? AND home=? AND id=? AND state='blocked' LIMIT 1",
              [home, id],
            ).getSingleOrNull() !=
            null) {
          throw ExpenseFailure.conflict;
        }
        await _insert(
          home,
          Expense(
            id: id,
            version: expected + 1,
            description: e.description,
            payerId: e.payerId,
            amount: e.amount,
            date: e.date,
            participantIds: e.participantIds,
          ),
          const Uuid().v4(),
          current?.data['created'] ?? DateTime.now().microsecondsSinceEpoch,
          next == null,
        );
        _db.notifyUpdates({const TableUpdate('bills')});
      });

  Pending _pending(QueryRow r) => (
    operation: r.data['operation'] as String,
    value: _expense(r.data),
    remove: r.data['removed'] == 1,
  );
  Future<Pending?> first(String home) async {
    final r = await _query(
      "SELECT * FROM bills WHERE uid=? AND home=? AND state='queued' ORDER BY rowid LIMIT 1",
      [home],
    ).getSingleOrNull();
    return r == null ? null : _pending(r);
  }

  Future<bool> hasPending() =>
      _query("SELECT 1 FROM bills WHERE uid=? AND state!='base' LIMIT 1")
          .getSingleOrNull()
          .then((r) => r != null);

  Future<void> mark(
    String home,
    Pending p, {
    required bool blocked,
  }) => _db.transaction(() async {
    if (blocked) {
      await _db.customStatement(
        "UPDATE bills SET state='blocked' WHERE uid=? AND home=? AND id=? AND state='queued'",
        [uid, home, p.value.id],
      );
    } else {
      await _db.customStatement(
        "UPDATE bills SET state='sent' WHERE uid=? AND home=? AND operation=?",
        [uid, home, p.operation],
      );
    }
    _db.notifyUpdates({const TableUpdate('bills')});
  });

  Future<void> apply(
    String home,
    int cursor,
    List<Change> changes,
    bool last,
  ) => _db.transaction(() async {
    if ((await position(home))?.cursor != cursor) {
      throw ExpenseFailure.forbidden;
    }
    await _db.batch((batch) {
      for (final c in changes) {
        batch.customStatement(
          "DELETE FROM bills WHERE uid=? AND home=? AND id=? AND state='base'",
          [uid, home, c.id],
        );
        if (c.value case final e?) {
          batch.customStatement(
            "INSERT INTO bills VALUES(?,?,?,'',?,?,?,?,?,?,?,0,'base')",
            [
              uid,
              home,
              c.id,
              e.version,
              e.payerId,
              e.amount,
              _day(e.date),
              e.description,
              jsonEncode(e.participantIds),
              c.created,
            ],
          );
        }
      }
      if (last) {
        batch.customStatement(
          "DELETE FROM bills WHERE uid=? AND home=? AND state='sent'",
          [uid, home],
        );
      }
      batch.customStatement(
        'UPDATE homes SET cursor=?,ready=max(ready,?) WHERE uid=? AND home=?',
        [
          changes.isEmpty ? cursor : changes.last.cursor,
          last ? 1 : 0,
          uid,
          home,
        ],
      );
    });
    _changed();
  });

  Stream<SyncStatus> status(String home) =>
      _query(
        """
    SELECT h.ready,b.* FROM homes h LEFT JOIN bills b ON h.uid=b.uid AND h.home=b.home AND b.state!='base'
      WHERE h.uid=? AND h.home=? ORDER BY b.rowid""",
        [home],
      ).watch().map((rows) {
        final blocked = <String, Pending>{};
        var count = 0;
        for (final r in rows) {
          if (r.data['state'] == 'blocked') {
            blocked[r.data['id']] = _pending(r);
          } else if (r.data['state'] != null) {
            count++;
          }
        }
        return SyncStatus(
          ready: rows.isNotEmpty && rows.first.data['ready'] == 1,
          pending: count,
          conflicts: [
            for (final p in blocked.values)
              (expense: p.value, removed: p.remove),
          ],
        );
      });

  Future<void> discard(String home, String id) => _db.transaction(() async {
    await _db.customStatement(
      "DELETE FROM bills WHERE uid=? AND home=? AND id=? AND state='blocked'",
      [uid, home, id],
    );
    _db.notifyUpdates({const TableUpdate('bills')});
  });
}
