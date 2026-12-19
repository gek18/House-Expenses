import 'package:cloud_firestore/cloud_firestore.dart';

import '../domain/expense.dart';
import '../domain/expense_repository.dart';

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
            (snapshot) => snapshot.docs.map((doc) {
              final data = doc.data();
              final day = (data['day'] as Timestamp).toDate().toUtc();
              return Expense(
                id: doc.id,
                description: data['description'] as String,
                payerId: data['payerId'] as String,
                amount: data['amount'] as int,
                date: DateTime(day.year, day.month, day.day),
                participantIds: (data['participants'] as List).cast<String>(),
              );
            }).toList(),
          );

  Iterable<Future<void>> _registerMissing(
    DocumentReference<Map<String, dynamic>> house,
    Expense expense,
    Set<dynamic> verified,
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
  Future<void> save(String houseId, Expense expense) async {
    final house = db.doc('houses/$houseId');
    final verified =
        ((await house.get()).data()?['expenseMembers'] as List? ?? []).toSet();
    if (expense.id.isNotEmpty) {
      final old = await _expenses(houseId).doc(expense.id).get();
      verified.addAll(old.get('participants') as List);
    }
    // Concurrent first uses can register the same ID. Array union is idempotent.
    await Future.wait(_registerMissing(house, expense, verified));
    final collection = _expenses(houseId);
    final ref = expense.id.isEmpty
        ? collection.doc()
        : collection.doc(expense.id);
    final date = expense.date;
    final data = <String, dynamic>{
      'description': expense.description,
      'payerId': expense.payerId,
      'amount': expense.amount,
      'day': DateTime.utc(date.year, date.month, date.day),
      'participants': expense.participantIds,
    };
    return db.runTransaction<void>((tx) async {
      if (expense.id.isEmpty) {
        tx.set(ref, data);
      } else {
        tx.update(ref, data);
      }
    });
  }

  @override
  Future<void> remove(String houseId, String id) =>
      db.runTransaction<void>((tx) async {
        tx.delete(_expenses(houseId).doc(id));
      });
}
