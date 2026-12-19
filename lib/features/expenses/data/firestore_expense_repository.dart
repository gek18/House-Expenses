import 'package:cloud_firestore/cloud_firestore.dart';

import '../domain/expense.dart';
import '../domain/expense_repository.dart';
import 'firestore_expense_codec.dart';

ExpenseFailure expenseFailureFromCode(String code) => switch (code) {
  'permission-denied' || 'unauthenticated' => ExpenseFailure.forbidden,
  'not-found' => ExpenseFailure.missing,
  'unavailable' || 'deadline-exceeded' => ExpenseFailure.network,
  _ => ExpenseFailure.unknown,
};

class FirestoreExpenseRepository implements ExpenseRepository {
  FirestoreExpenseRepository(this.db);
  final FirebaseFirestore db;
  CollectionReference<Map<String, dynamic>> _expenses(String id) =>
      db.collection('houses/$id/expenses');

  // Store calendar days at UTC midnight so travel never changes a bill's month.
  @override
  Stream<List<Expense>> watchMonth(String houseId, DateTime month) =>
      _expenses(houseId)
          .where(
            'day',
            isGreaterThanOrEqualTo: DateTime.utc(month.year, month.month),
            isLessThan: DateTime.utc(month.year, month.month + 1),
          )
          .orderBy('day', descending: true)
          .snapshots()
          .map(
            (snapshot) => List<Expense>.unmodifiable(
              snapshot.docs.map(
                (doc) => FirestoreExpenseCodec.decode(doc.id, doc.data()),
              ),
            ),
          )
          .handleError((Object error, StackTrace stack) {
            Error.throwWithStackTrace(
              expenseFailureFromCode((error as FirebaseException).code),
              stack,
            );
          }, test: (error) => error is FirebaseException);

  Future<void> _write(Future<void> Function() operation) async {
    try {
      await operation();
    } on FirebaseException catch (error, stack) {
      Error.throwWithStackTrace(expenseFailureFromCode(error.code), stack);
    }
  }

  Iterable<Future<void>> _registerMissing(
    DocumentReference<Map<String, dynamic>> house,
    Expense expense,
    Set<String> verified,
  ) sync* {
    for (final uid in expense.participantIds.where(
      (id) => !verified.contains(id),
    )) {
      yield db.runTransaction<void>((tx) async {
        tx.update(house, {
          'expenseMembers': FieldValue.arrayUnion([uid]),
        });
      });
    }
  }

  @override
  Future<void> save(String houseId, Expense expense) => _write(() async {
    final house = db.doc('houses/$houseId');
    final verified =
        ((await house.get()).data()?['expenseMembers'] as List? ?? [])
            .cast<String>()
            .toSet();
    if (expense.id.isNotEmpty) {
      final old = await _expenses(houseId).doc(expense.id).get();
      if (!old.exists) throw ExpenseFailure.missing;
      verified.addAll((old.get('participants') as List).cast<String>());
    }
    // Concurrent first uses can register the same ID. Array union is idempotent.
    await Future.wait(_registerMissing(house, expense, verified));
    final collection = _expenses(houseId);
    final ref = expense.id.isEmpty
        ? collection.doc()
        : collection.doc(expense.id);
    final data = FirestoreExpenseCodec.encode(expense);
    return db.runTransaction<void>((tx) async {
      if (expense.id.isEmpty) {
        tx.set(ref, data);
      } else {
        tx.update(ref, data);
      }
    });
  });

  @override
  Future<void> remove(String houseId, String id) => _write(
    () => db.runTransaction<void>((tx) async {
      tx.delete(_expenses(houseId).doc(id));
    }),
  );
}
