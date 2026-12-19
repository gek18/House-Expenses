import 'package:cloud_firestore/cloud_firestore.dart';

import '../domain/expense.dart';
import '../domain/expense_repository.dart';

/// Calendar days are UTC midnight on the wire, local calendar dates in the app.
abstract final class FirestoreExpenseCodec {
  static Map<String, dynamic> encode(Expense expense) {
    final date = expense.date;
    return {
      'description': expense.description,
      'payerId': expense.payerId,
      'amount': expense.amount,
      'day': Timestamp.fromDate(DateTime.utc(date.year, date.month, date.day)),
      'participants': expense.participantIds,
    };
  }

  static Expense decode(String id, Map<String, dynamic> data) {
    if (data
        case {
          'description': String description,
          'payerId': String payerId,
          'amount': int amount,
          'day': Timestamp timestamp,
          'participants': List people,
        }
        when amount > 0 &&
            people.isNotEmpty &&
            people.every((id) => id is String)) {
      final day = timestamp.toDate().toUtc();
      return Expense(
        id: id,
        description: description,
        payerId: payerId,
        amount: amount,
        date: DateTime(day.year, day.month, day.day),
        participantIds: people.cast<String>(),
      );
    }
    throw ExpenseFailure.invalidData;
  }
}
