import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/action_controller.dart';
import '../domain/expense.dart';
import '../domain/expense_repository.dart';

final expenseRepositoryProvider = Provider<ExpenseRepository>(
  (ref) => throw StateError('Missing ExpenseRepository'),
);

typedef ExpenseScope = ({String houseId, String userId});

final clockProvider = Provider<DateTime Function()>((_) => DateTime.now);

final expenseMonthProvider = NotifierProvider.autoDispose
    .family<ExpenseMonthViewModel, DateTime, ExpenseScope>(
      ExpenseMonthViewModel.new,
    );

class ExpenseMonthViewModel extends Notifier<DateTime> {
  ExpenseMonthViewModel(this.scope);
  final ExpenseScope scope;
  DateTime _month(DateTime value) => DateTime(value.year, value.month);
  DateTime get today => ref.read(clockProvider)();
  @override
  DateTime build() => _month(ref.watch(clockProvider)());
  bool get canGoBack => state.isAfter(DateTime(1900));
  bool get canGoForward => state.isBefore(_month(today));
  void previous() {
    if (canGoBack) state = DateTime(state.year, state.month - 1);
  }

  void next() {
    if (canGoForward) state = DateTime(state.year, state.month + 1);
  }

  void show(DateTime date) => state = _month(date);
}

final monthlyExpensesProvider = StreamProvider.autoDispose
    .family<List<Expense>, ExpenseScope>((ref, scope) {
      final month = ref.watch(expenseMonthProvider(scope));
      return ref
          .watch(expenseRepositoryProvider)
          .watchMonth(scope.houseId, month);
    });

final expenseActionsProvider = NotifierProvider.autoDispose
    .family<ExpenseActionsViewModel, AsyncValue<void>, ExpenseScope>(
      ExpenseActionsViewModel.new,
    );

class ExpenseActionsViewModel extends ActionController {
  ExpenseActionsViewModel(this.scope);
  final ExpenseScope scope;
  bool owns(Expense expense) => expense.payerId == scope.userId;

  Future<bool> save(Expense expense) => perform(() async {
    if (!owns(expense)) throw ExpenseFailure.notOwner;
    await ref.read(expenseRepositoryProvider).save(scope.houseId, expense);
    if (ref.mounted) {
      ref.read(expenseMonthProvider(scope).notifier).show(expense.date);
    }
  });

  Future<bool> remove(Expense expense) => perform(() async {
    if (!owns(expense)) throw ExpenseFailure.notOwner;
    await ref
        .read(expenseRepositoryProvider)
        .remove(scope.houseId, expense.id, expectedVersion: expense.version);
  });
}

String expenseActionError(Object? error) => switch (error) {
  ExpenseFailure.conflict =>
    'تغيّر المصروف أو سبق حفظه. ارجع للقائمة وراجع أحدث نسخة.',
  ExpenseFailure.missing => 'المصروف لم يعد موجودًا. ارجع للقائمة.',
  ExpenseFailure.notOwner => 'فقط من سجّل المصروف يقدر يعدّله أو يحذفه.',
  ExpenseFailure.forbidden => 'لم تعد لديك صلاحية الوصول إلى هذا البيت.',
  ExpenseFailure.invalidData =>
    'راجع بيانات المصروف والمشاركين وافتح النموذج من جديد.',
  ExpenseFailure.network =>
    'تعذّر تأكيد العملية. تحقق من الاتصال وراجع القائمة قبل إعادة المحاولة.',
  _ => 'تعذّر تنفيذ العملية. حاول مجددًا.',
};
