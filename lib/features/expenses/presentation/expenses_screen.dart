import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/currency.dart';
import '../domain/expense.dart';
import '../../../core/midnight.dart';
import 'dashboard.dart';
import 'house_dock.dart';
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
  HousePage page = HousePage.home;
  void _show(HousePage next) => setState(() => page = next);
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
    final owner = widget.members[widget.payerId] ?? '';
    Widget row(Expense e) {
      final mine = actions.owns(e);
      return ExpenseRow(
        expense: e,
        payer: mine ? 'أنت' : widget.members[e.payerId] ?? 'ساكن سابق',
        currency: widget.currency,
        detailed: page == HousePage.expenses,
        onEdit: mine && !busy ? () => _open(e) : null,
        onDelete: mine && !busy ? () => _delete(e) : null,
      );
    }

    final compact = MediaQuery.sizeOf(context).height < 460;
    return PopScope(
      canPop: page == HousePage.home,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _show(HousePage.home);
      },
      child: Scaffold(
        bottomNavigationBar: HouseDock(
          page: page,
          select: _show,
          onHouse: widget.onOpenHouse,
          onAdd: !busy && widget.members.containsKey(widget.payerId)
              ? () => _open()
              : null,
        ),
        body: SafeArea(
          bottom: false,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: Pressable(
                            onTap: widget.onOpenHouse,
                            child: Row(
                              children: [
                                const HouseMark(),
                                const SizedBox(width: 10),
                                Flexible(
                                  child: Text(
                                    widget.houseName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge,
                                  ),
                                ),
                                const Icon(Icons.expand_more),
                              ],
                            ),
                          ),
                        ),
                        Tooltip(
                          message: 'حسابي',
                          child: Pressable(
                            onTap: widget.onOpenAccount,
                            child: Center(
                              child: CircleAvatar(
                                radius: 19,
                                backgroundColor: context.ink.tile,
                                foregroundColor: Midnight.white,
                                child: Text(
                                  owner.isEmpty ? '؟' : owner.characters.first,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 19,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const SizedBox(width: 16),
                      const Expanded(child: Divider()),
                      IconButton(
                        tooltip: 'الشهر السابق',
                        onPressed: calendar.canGoBack
                            ? calendar.previous
                            : null,
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Flexible(
                        flex: 2,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              local
                                  .formatMonthYear(month)
                                  .replaceAllMapped(
                                    RegExp('[٠-٩]'),
                                    (m) => (m[0]!.codeUnitAt(0) - 0x660)
                                        .toString(),
                                  ),
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'الشهر التالي',
                        onPressed: calendar.canGoForward ? calendar.next : null,
                        icon: const Icon(Icons.chevron_right),
                      ),
                      const Expanded(child: Divider()),
                      const SizedBox(width: 16),
                    ],
                  ),
                  if (!compact) const SizedBox(height: 4),
                  Expanded(
                    child: switch (page) {
                      HousePage.home => Dashboard(
                        key: ValueKey(month),
                        scope: scope,
                        currency: widget.currency,
                        row: row,
                        onSeeAll: () => _show(HousePage.expenses),
                      ),
                      HousePage.accounts => MonthlyAccountsView(
                        key: ValueKey(month),
                        scope: scope,
                        members: widget.members,
                        currency: widget.currency,
                      ),
                      HousePage.expenses =>
                        ref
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
                                  ? const Center(child: EmptyExpenses())
                                  : ListView.separated(
                                      key: ValueKey(month),
                                      padding: const EdgeInsets.fromLTRB(
                                        16,
                                        0,
                                        16,
                                        12,
                                      ),
                                      itemCount: items.length,
                                      separatorBuilder: (_, _) =>
                                          const Divider(height: 1),
                                      itemBuilder: (_, i) => row(items[i]),
                                    ),
                            ),
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
