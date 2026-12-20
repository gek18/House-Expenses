import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/midnight.dart';

import '../../../core/currency.dart';
import '../domain/member_statement.dart';
import '../domain/money.dart';
import 'expenses_view_model.dart';
import 'monthly_accounts_view_model.dart';

class MonthlyAccountsView extends ConsumerWidget {
  const MonthlyAccountsView({
    required this.scope,
    required this.members,
    required this.currency,
    super.key,
  });
  final ExpenseScope scope;
  final Map<String, String> members;
  final Currency currency;

  String _money(int amount) =>
      '${decimalAmount(amount, currency)} ${currency.symbol}';
  String _balance(int value, {bool mine = false}) {
    if (value == 0) return 'الصافي صفر';
    final direction = value > 0
        ? (mine ? 'لك' : 'له')
        : (mine ? 'عليك' : 'عليه');
    return '$direction ${_money(value.abs())}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(
      monthlyAccountsProvider((scope: scope, members: members)),
    );
    final theme = Theme.of(context);
    return state.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => Center(
        child: TextButton(
          onPressed: () => ref.invalidate(monthlyExpensesProvider(scope)),
          child: const Text('تعذر تحميل الحسابات. حاول مجدداً'),
        ),
      ),
      data: (model) {
        final accounts = model.accounts;
        if (accounts.total == 0) {
          return const Center(child: Text('لا توجد مصاريف لهذا الشهر'));
        }
        final me = accounts.statements[scope.userId];
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            Panel(
              padding: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Text(
                      'إجمالي مصاريف الشهر',
                      style: theme.textTheme.labelLarge,
                    ),
                    Text(
                      _money(accounts.total),
                      style: theme.textTheme.headlineSmall,
                    ),
                    if (me != null) ...[
                      const Divider(),
                      Text(
                        'صافي رصيدك هذا الشهر',
                        style: theme.textTheme.labelLarge,
                      ),
                      Text(
                        _balance(me.balance, mine: true),
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: context.ink.highlight,
                        ),
                      ),
                      Text(
                        'دفعت ${_money(me.paid)}  ·  حصتك ${_money(me.share)}',
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text('المبالغ بين السكان', style: theme.textTheme.titleLarge),
            if (accounts.directPayments.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('كل ساكن دفع حصته بنفسه'),
              )
            else
              for (final item in accounts.directPayments)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.people_outline),
                    title: Text(
                      'دفع ${model.name(item.payer)} عن ${model.name(item.participant)}',
                    ),
                    subtitle: Text(
                      _money(item.amount),
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ),
            const SizedBox(height: 20),
            Text('كشف كل ساكن', style: theme.textTheme.titleLarge),
            for (final id in model.orderedIds)
              _statement(context, model, accounts.statements[id]!),
          ],
        );
      },
    );
  }

  Widget _statement(
    BuildContext context,
    AccountsViewModel model,
    MemberStatement statement,
  ) {
    final id = statement.memberId;
    return ExpansionTile(
      key: ValueKey(id),
      leading: CircleAvatar(
        backgroundColor: context.ink.tile,
        foregroundColor: context.ink.text,
        child: Text(model.name(id).characters.first),
      ),
      title: Text(model.name(id)),
      subtitle: Text(_balance(statement.balance, mine: id == scope.userId)),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('مجموع ما دفعه ${_money(statement.paid)}'),
        Text('مجموع حصته ${_money(statement.share)}'),
        if (statement.lines.isEmpty)
          const Text('لم يشارك في أي مصروف هذا الشهر'),
        for (final line in statement.lines) ...[
          const Divider(),
          Text(
            line.expense.description,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          Text(
            '${MaterialLocalizations.of(context).formatMediumDate(line.expense.date)} · دفعها ${model.name(line.expense.payerId)}',
          ),
          Text(
            'المبلغ ${_money(line.expense.amount)}  ·  حصته ${_money(line.share)}',
          ),
          Text(_balance(line.paid - line.share, mine: id == scope.userId)),
        ],
      ],
    );
  }
}
