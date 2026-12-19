import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/currency.dart';
import '../domain/expense.dart';
import '../domain/money.dart';
import 'expenses_view_model.dart';
import 'expense_form.dart';
import 'monthly_accounts_view.dart';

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
  bool _accounts = false;
  ExpenseScope get scope => (houseId: widget.houseId, userId: widget.payerId);

  void _open([Expense? original]) {
    final actions = expenseActionsProvider(scope);
    if (ref.read(actions).isLoading) return;
    if (ref.read(actions).hasError) ref.invalidate(actions);
    final form = ExpenseForm(
      original: original,
      payerId: widget.payerId,
      members: widget.members,
      currency: widget.currency,
      today: ref.read(clockProvider)(),
      houseId: widget.houseId,
    );
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => form));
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
    final removed = await ref
        .read(expenseActionsProvider(scope).notifier)
        .remove(e);
    if (mounted && !removed) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('تعذر حذف المصروف')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = monthlyExpensesProvider(scope);
    final month = ref.watch(expenseMonthProvider(scope));
    final calendar = ref.watch(expenseMonthProvider(scope).notifier);
    final actions = ref.watch(expenseActionsProvider(scope).notifier);
    final busy = ref.watch(expenseActionsProvider(scope)).isLoading;
    final local = MaterialLocalizations.of(context);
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
      floatingActionButton: _accounts
          ? null
          : FloatingActionButton.extended(
              onPressed: !busy && widget.members.containsKey(widget.payerId)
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
                      onPressed: calendar.canGoBack ? calendar.previous : null,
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
                      onPressed: calendar.canGoForward ? calendar.next : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: SegmentedButton<bool>(
                    showSelectedIcon: false,
                    expandedInsets: EdgeInsets.zero,
                    segments: const [
                      ButtonSegment(value: false, label: Text('المصاريف')),
                      ButtonSegment(value: true, label: Text('الحسابات')),
                    ],
                    selected: {_accounts},
                    onSelectionChanged: (value) =>
                        setState(() => _accounts = value.single),
                  ),
                ),
                Expanded(
                  child: _accounts
                      ? MonthlyAccountsView(
                          key: ValueKey(month),
                          scope: scope,
                          members: widget.members,
                          currency: widget.currency,
                        )
                      : ref
                            .watch(provider)
                            .when(
                              loading: () => const Center(
                                child: CircularProgressIndicator(),
                              ),
                              error: (_, _) => Center(
                                child: TextButton(
                                  onPressed: () => ref.invalidate(provider),
                                  child: const Text(
                                    'تعذر تحميل المصاريف. حاول مجدداً',
                                  ),
                                ),
                              ),
                              data: (items) => items.isEmpty
                                  ? const Center(
                                      child: Text('لا توجد مصاريف بعد'),
                                    )
                                  : ListView.builder(
                                      padding: const EdgeInsets.only(
                                        bottom: 96,
                                      ),
                                      itemCount: items.length,
                                      itemBuilder: (_, i) {
                                        final e = items[i];
                                        final mine = actions.owns(e);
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
                                                  enabled: !busy,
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
                                                      child: Text(
                                                        'تعديل المصروف',
                                                      ),
                                                    ),
                                                    PopupMenuItem(
                                                      value: 'delete',
                                                      child: Text(
                                                        'حذف المصروف',
                                                      ),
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
