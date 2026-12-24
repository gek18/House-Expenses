import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/currency.dart';
import '../domain/expense.dart';
import '../../../core/midnight.dart';
import '../../../core/settings.dart';
import '../../../services/house_services.dart';
import 'dashboard.dart';
import 'expense_list.dart';
import 'house_dock.dart';
import 'expenses_view_model.dart';
import 'expense_form.dart';
import 'monthly_accounts_view.dart';
import 'sync_notice.dart';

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
  bool _reviewOnly = true;
  void _show(HousePage next) {
    if (page == HousePage.expenses &&
        next == HousePage.home &&
        _reviewOnly &&
        !ref.read(expenseActionsProvider(scope)).isLoading &&
        (ref.read(monthlyExpensesProvider(scope)).value?.isNotEmpty ?? false)) {
      context
          .findAncestorStateOfType<HouseServicesState>()
          ?.ads
          .finishedReview();
    }
    if (next == HousePage.expenses && page != next) _reviewOnly = true;
    setState(() => page = next);
  }

  ExpenseScope get scope => (houseId: widget.houseId, userId: widget.payerId);

  void _open([Expense? original]) {
    _reviewOnly = false;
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
    _reviewOnly = false;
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
    if (mounted) {
      context.notifyUser(
        removed
            ? 'تم حذف المصروف'
            : expenseActionError(ref.read(expenseActionsProvider(scope)).error),
      );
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
                        SettingsButton(onAccount: widget.onOpenAccount),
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
                  SyncNotice(
                    home: widget.houseId,
                    currency: widget.currency,
                    members: widget.members,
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
                              data: (items) => ExpenseList(
                                key: ValueKey(month),
                                items: items,
                                userId: widget.payerId,
                                members: widget.members,
                                row: row,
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
