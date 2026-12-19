import '../domain/money.dart';

import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../domain/expense.dart';
import 'expense_controller.dart';
import 'expense_form.dart';

class ExpensesScreen extends ConsumerStatefulWidget {
  const ExpensesScreen({
    required this.houseName,
    required this.houseId,
    required this.currency,
    required this.payerId,
    required this.members,
    required this.onOpenHouse,
    required this.onOpenAccount,
    super.key,
  });

  final String houseName, houseId;
  final Currency currency;
  final String payerId;
  final Map<String, String> members;
  final VoidCallback onOpenHouse;
  final VoidCallback onOpenAccount;

  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> {
  static DateTime _month(DateTime date) => DateTime(date.year, date.month);
  DateTime month = _month(DateTime.now());
  void _open([Expense? original]) {
    final repository = ref.read(expenseRepositoryProvider);
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ExpenseForm(
          original: original,
          payerId: widget.payerId,
          members: widget.members,
          currency: widget.currency,
          today: DateTime.now(),
          save: (expense) async {
            await repository.save(widget.houseId, expense);
            if (mounted) {
              setState(() => month = _month(expense.date));
            }
          },
        ),
      ),
    );
  }

  Future<void> _delete(Expense e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف المصروف؟'),
        content: Text(e.description),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    try {
      await ref.read(expenseRepositoryProvider).remove(widget.houseId, e.id);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('تعذر حذف المصروف')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = monthlyExpensesProvider((
      houseId: widget.houseId,
      userId: widget.payerId,
      month: month,
    ));
    final local = MaterialLocalizations.of(context);
    final current = _month(DateTime.now());
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.houseName),
        actions: [
          IconButton(
            tooltip: 'السكان ورمز الدعوة',
            icon: const Icon(Icons.group),
            onPressed: widget.onOpenHouse,
          ),
          IconButton(
            tooltip: 'حسابي',
            icon: const Icon(Icons.account_circle),
            onPressed: widget.onOpenAccount,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: widget.members.containsKey(widget.payerId)
            ? () => _open()
            : null,
        icon: const Icon(Icons.add),
        label: const Text('إضافة مصروف'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'الشهر السابق',
                      onPressed: month.year == 1900 && month.month == 1
                          ? null
                          : () => setState(
                              () => month = DateUtils.addMonthsToMonthDate(
                                month,
                                -1,
                              ),
                            ),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: Text(
                        '${local.formatMonthYear(month)} · ${widget.currency.code}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                    IconButton(
                      tooltip: 'الشهر التالي',
                      onPressed: month.isBefore(current)
                          ? () => setState(
                              () => month = DateUtils.addMonthsToMonthDate(
                                month,
                                1,
                              ),
                            )
                          : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                Expanded(
                  child: ref
                      .watch(provider)
                      .when(
                        loading: () =>
                            const Center(child: CircularProgressIndicator()),
                        error: (_, _) => Center(
                          child: TextButton(
                            onPressed: () => ref.invalidate(provider),
                            child: const Text(
                              'تعذر تحميل المصاريف. حاول مجدداً',
                            ),
                          ),
                        ),
                        data: (items) => items.isEmpty
                            ? const Center(child: Text('لا توجد مصاريف بعد'))
                            : ListView.builder(
                                padding: const EdgeInsets.only(bottom: 96),
                                itemCount: items.length,
                                itemBuilder: (_, i) {
                                  final e = items[i];
                                  final mine = e.payerId == widget.payerId;
                                  final name = mine
                                      ? 'أنت'
                                      : widget.members[e.payerId] ??
                                            'ساكن سابق';
                                  return ListTile(
                                    title: Text(e.description),
                                    subtitle: Text(
                                      '$name · ${local.formatMediumDate(e.date)}\n${decimalAmount(e.amount, widget.currency)} ${widget.currency.symbol}',
                                    ),
                                    isThreeLine: true,
                                    trailing: mine
                                        ? PopupMenuButton<String>(
                                            tooltip: 'خيارات المصروف',
                                            onSelected: (choice) {
                                              if (choice == 'delete') {
                                                _delete(e);
                                              } else {
                                                _open(e);
                                              }
                                            },
                                            itemBuilder: (_) => const [
                                              PopupMenuItem(
                                                value: 'edit',
                                                child: Text('تعديل المصروف'),
                                              ),
                                              PopupMenuItem(
                                                value: 'delete',
                                                child: Text('حذف المصروف'),
                                              ),
                                            ],
                                          )
                                        : null,
                                  );
                                },
                              ),
                      ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
