import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/currency.dart';
import '../domain/expense.dart';
import '../domain/money.dart';

/// Each route owns a distinct draft, including the original participant snapshot.
class ExpenseFormArgs {
  ExpenseFormArgs({
    required this.payerId,
    required this.currency,
    required this.today,
    required Iterable<String> members,
    this.original,
  }) : choices = Set.unmodifiable({...members, ...?original?.participantIds});
  final String payerId;
  final Currency currency;
  final DateTime today;
  final Set<String> choices;
  final Expense? original;
  late final String creationId = const Uuid().v4();
}

typedef ExpenseDraft = ({DateTime date, Set<String> selected});
final expenseFormProvider = NotifierProvider.autoDispose
    .family<ExpenseFormViewModel, ExpenseDraft, ExpenseFormArgs>(
      ExpenseFormViewModel.new,
    );

class ExpenseFormViewModel extends Notifier<ExpenseDraft> {
  ExpenseFormViewModel(this.args);
  final ExpenseFormArgs args;
  @override
  ExpenseDraft build() {
    final today = args.today;
    return (
      date: args.original?.date ?? DateTime(today.year, today.month, today.day),
      selected: Set<String>.unmodifiable(
        args.original?.participantIds ?? args.choices,
      ),
    );
  }

  bool get allSelected => state.selected.containsAll(args.choices);
  void selectDate(DateTime date) =>
      state = (date: date, selected: state.selected);
  void toggleAll() => state = (
    date: state.date,
    selected: allSelected ? const <String>{} : args.choices,
  );
  void select(String id, bool selected) {
    if (!args.choices.contains(id)) return;
    final ids = {...state.selected};
    if (selected) {
      ids.add(id);
    } else {
      ids.remove(id);
    }
    state = (date: state.date, selected: Set<String>.unmodifiable(ids));
  }

  bool validAmount(String text) => parseMinorUnits(text, args.currency) != null;
  bool validDescription(String text) => text.trim().isNotEmpty;
  bool canPreview(String amount, String description) =>
      state.selected.isNotEmpty &&
      validAmount(amount) &&
      validDescription(description);

  Expense? preview(String amount, String description) {
    if (!canPreview(amount, description)) return null;
    return Expense(
      id: args.original?.id ?? '',
      version: args.original?.version ?? 0,
      creationId: args.original == null ? args.creationId : null,
      description: description.trim(),
      amount: parseMinorUnits(amount, args.currency)!,
      date: state.date,
      payerId: args.original?.payerId ?? args.payerId,
      participantIds: state.selected,
    );
  }
}
