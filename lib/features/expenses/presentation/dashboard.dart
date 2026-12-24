import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../services/ads.dart';
import '../../../core/currency.dart';
import '../../../core/midnight.dart';
import '../domain/expense.dart';
import '../domain/money.dart';
import 'dashboard_view_model.dart';
import 'expenses_view_model.dart';

String displayAmount(int value, Currency currency) {
  final parts = decimalAmount(value, currency).split('.');
  final whole = parts.first.replaceAllMapped(
    RegExp(r'\d(?=(\d{3})+$)'),
    (m) => '${m[0]},',
  );
  final fraction = parts.last.contains(RegExp('[1-9]')) ? '.${parts.last}' : '';
  return '$whole$fraction ${currency.symbol}';
}

class Dashboard extends ConsumerWidget {
  const Dashboard({
    required this.scope,
    required this.currency,
    required this.row,
    required this.onSeeAll,
    super.key,
  });
  final ExpenseScope scope;
  final Currency currency;
  final Widget Function(Expense) row;
  final VoidCallback onSeeAll;

  String money(int n) => displayAmount(n, currency);

  Widget _summary(BuildContext context, DashboardViewModel model) {
    final me = model.statement;
    final stats = [
      ('حصتك', me.share, false),
      ('دفعت', me.paid, false),
      ('لك', me.receivable, true),
      ('عليك', me.payable, true),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final large =
            MediaQuery.textScalerOf(context).scale(14) > 20 ||
            box.maxWidth < 305;
        final stacked =
            large || stats.any((e) => money(e.$2).length > box.maxWidth / 46);
        final wideTotal =
            large || money(model.total).length > box.maxWidth / 26;
        final height = (box.maxWidth * .44).clamp(135.0, 250.0);
        return Column(
          children: [
            Stack(
              alignment: Alignment.centerRight,
              children: [
                SizedBox(width: box.maxWidth, height: height),
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: box.maxWidth * (wideTotal ? .35 : .59),
                  child: const VillaArt(),
                ),
                Padding(
                  padding: EdgeInsets.only(
                    right: 16,
                    left: box.maxWidth * (wideTotal ? .32 : .49),
                    bottom: height * .1,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'إجمالي المصاريف',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 17,
                        ),
                      ),
                      const SizedBox(height: 6),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          money(model.total),
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(
                            fontSize: 50,
                            fontWeight: FontWeight.w700,
                            height: 1.24,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 13),
              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
              decoration: BoxDecoration(
                color: context.ink.panel,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(
                  color: context.ink.secondary.withValues(alpha: .46),
                  width: .7,
                ),
              ),
              child: Flex(
                direction: stacked ? Axis.vertical : Axis.horizontal,
                children: [
                  for (final (index, (label, value, highlight))
                      in stats.indexed) ...[
                    if (index > 0 && !stacked)
                      const SizedBox(
                        height: 42,
                        child: VerticalDivider(width: 14),
                      ),
                    Flexible(
                      flex: stacked ? 0 : 1,
                      fit: stacked ? FlexFit.loose : FlexFit.tight,
                      child: Flex(
                        direction: stacked ? Axis.horizontal : Axis.vertical,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            label,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          SizedBox(height: 4, width: stacked ? 14 : 0),
                          Flexible(
                            flex: stacked ? 1 : 0,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                money(value),
                                textDirection: TextDirection.ltr,
                                style: TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w700,
                                  color: highlight
                                      ? context.ink.highlight
                                      : context.ink.text,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(dashboardProvider(scope))
      .when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: TextButton(
            onPressed: () => ref.invalidate(monthlyExpensesProvider(scope)),
            child: const Text('تعذر تحميل المصاريف. حاول مجدداً'),
          ),
        ),
        data: (model) => SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _summary(context, model),
              const AdSlot(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'آخر المصاريف',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        TextButton(
                          onPressed: onSeeAll,
                          style: TextButton.styleFrom(padding: EdgeInsets.zero),
                          child: const Text('عرض الكل'),
                        ),
                      ],
                    ),
                    const Divider(height: 1),
                    if (model.recent.isEmpty) const EmptyExpenses(),
                    for (final item in model.recent) ...[
                      row(item),
                      const Divider(height: 1),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}

class EmptyExpenses extends StatelessWidget {
  const EmptyExpenses({super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.receipt_long_outlined,
          color: context.ink.secondary,
          size: 32,
        ),
        SizedBox(height: 8),
        Text(
          'لا توجد مصاريف بعد',
          style: TextStyle(color: context.ink.secondary),
        ),
        Text(
          'اضغط على + لإضافة مصروف، أو افتح السكان لدعوة زملائك.',
          textAlign: TextAlign.center,
          style: TextStyle(color: context.ink.secondary, fontSize: 13),
        ),
      ],
    ),
  );
}

class ExpenseRow extends StatelessWidget {
  const ExpenseRow({
    super.key,
    required this.expense,
    required this.payer,
    required this.currency,
    required this.onEdit,
    required this.onDelete,
    required this.detailed,
  });
  final Expense expense;
  final String payer;
  final Currency currency;
  final VoidCallback? onEdit, onDelete;
  final bool detailed;
  IconData get _icon {
    final label = expense.description.toLowerCase();
    if (RegExp('كهرب|طاقة|electric').hasMatch(label)) {
      return Icons.bolt_outlined;
    }
    if (RegExp('نت|wifi|internet').hasMatch(label)) return Icons.wifi;
    if (RegExp('ماء|مياه').hasMatch(label)) return Icons.water_drop_outlined;
    if (RegExp('إيجار|ايجار|rent').hasMatch(label)) return Icons.home_outlined;
    if (RegExp('سوق|مشتري|بقال|خبز|طعام|market').hasMatch(label)) {
      return Icons.shopping_cart_outlined;
    }
    return Icons.receipt_long_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final label = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          expense.description,
          maxLines: detailed ? null : 2,
          overflow: detailed ? null : TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
        ),
        Text(
          'دفع $payer',
          style: TextStyle(fontSize: 14, color: context.ink.secondary),
        ),
        if (detailed)
          Text(
            MaterialLocalizations.of(context).formatMediumDate(expense.date),
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
    final amount = Text(
      displayAmount(expense.amount, currency),
      textDirection: TextDirection.ltr,
      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 19),
    );
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Container(
            width: 43,
            height: 43,
            decoration: BoxDecoration(
              color: context.ink.panel,
              border: Border.all(color: context.ink.tile),
              borderRadius: Midnight.small,
            ),
            child: Icon(_icon, size: 25, color: context.ink.highlight),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: LayoutBuilder(
              builder: (ctx, box) =>
                  box.maxWidth < 230 ||
                      MediaQuery.textScalerOf(ctx).scale(16) > 21
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [label, amount],
                    )
                  : Row(
                      children: [
                        Expanded(child: label),
                        const SizedBox(width: 8),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: box.maxWidth * .48,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: amount,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
          if (detailed && onEdit != null)
            Icon(Icons.more_vert, color: context.ink.secondary),
        ],
      ),
    );
    if (onEdit == null) return content;
    return PopupMenuButton<String>(
      tooltip: 'خيارات المصروف',
      onSelected: (value) => value == 'edit' ? onEdit!() : onDelete!(),
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'edit', child: Text('تعديل المصروف')),
        PopupMenuItem(value: 'delete', child: Text('حذف المصروف')),
      ],
      child: content,
    );
  }
}
