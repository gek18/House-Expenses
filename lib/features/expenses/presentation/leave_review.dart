import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/currency.dart';
import '../../../core/midnight.dart';
import 'dashboard.dart';
import 'expenses_view_model.dart';
import 'monthly_accounts_view_model.dart';

class LeaveReview extends ConsumerWidget {
  const LeaveReview({super.key, required this.account, required this.currency});
  final AccountKey account;
  final Currency currency;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(expenseMonthProvider(account.scope));
    final id = account.scope.userId;
    final value = ref.watch(monthlyAccountsProvider(account));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        const Text(
          'إذا كنت تدفع اشتراك البيت، فالمغادرة لا توقف التجديد. يمكنك إلغاؤه من المتجر قبل المغادرة.',
        ),
        Text(
          MaterialLocalizations.of(context).formatMonthYear(month),
          style: TextStyle(
            color: context.ink.highlight,
            fontWeight: FontWeight.bold,
          ),
        ),
        value.when(
          loading: () => const Text('جارٍ مراجعة الحساب…'),
          error: (_, _) =>
              const Text('تعذّر التحقق من المبالغ. راجع حساباتك قبل المغادرة.'),
          data: (model) {
            final entries = model.paymentsFor(id);
            if (entries.isEmpty) {
              return const Text('لا توجد مبالغ مشتركة تخصك في هذا الشهر.');
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                for (final item in entries)
                  Text(
                    item.payer == id
                        ? 'لك على ${model.name(item.participant)} ${displayAmount(item.amount, currency)}'
                        : 'عليك لـ${model.name(item.payer)} ${displayAmount(item.amount, currency)}',
                  ),
                Text(
                  'هذه المبالغ لا تشمل أي تسديدات تمت بينكم.',
                  style: TextStyle(color: context.ink.secondary),
                ),
              ],
            );
          },
        ),
        const Text(
          'راجع بقية الأشهر مع السكان قبل المغادرة. ستفقد الوصول إلى الحسابات وستحتاج إلى رمز الدعوة للعودة.',
        ),
      ],
    );
  }
}
