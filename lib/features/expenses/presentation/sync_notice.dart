import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/currency.dart';
import '../../../core/midnight.dart';
import '../domain/expense_repository.dart';
import '../domain/money.dart';
import 'expenses_view_model.dart';

final _status = StreamProvider.autoDispose.family<SyncStatus, String>((
  ref,
  home,
) {
  final repo = ref.watch(expenseRepositoryProvider);
  if (repo is OfflineExpenses) return (repo as OfflineExpenses).status(home);
  return const Stream.empty();
});

class SyncNotice extends ConsumerWidget {
  const SyncNotice({
    super.key,
    required this.home,
    required this.currency,
    required this.members,
  });
  final String home;
  final Currency currency;
  final Map<String, String> members;

  Future<void> _review(
    BuildContext context,
    OfflineExpenses sync,
    SyncStatus status,
  ) async {
    final draft = status.conflicts.first;
    final e = draft.expense;
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(
          draft.removed ? 'تعذّر حذف المصروف' : 'تعذّرت مزامنة المصروف',
        ),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            const Text(
              'تغيّرت بيانات المصروف أو المشاركين. لم نعتمد هذا التغيير في الحسابات. انسخ ما تحتاجه قبل تجاهل التعديل المحلي.',
            ),
            SelectableText(
              [
                e.description,
                MaterialLocalizations.of(ctx).formatMediumDate(e.date),
                '${decimalAmount(e.amount, currency)} ${currency.symbol}',
                for (final part in e.shares.entries)
                  "${members[part.key] ?? 'ساكن سابق'} · ${decimalAmount(part.value, currency)}",
              ].join('\n'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('احتفظ به'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('تجاهل التغيير المحلي'),
          ),
        ],
      ),
    );
    if (discard == true && context.mounted) {
      try {
        await sync.discard(home, e.id);
      } on Exception {
        if (context.mounted) {
          context.notifyUser('تعذّر تجاهل التغيير. حاول مجددًا.');
        }
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(expenseRepositoryProvider);
    if (repo is! OfflineExpenses) return const SizedBox.shrink();
    final sync = repo as OfflineExpenses;
    final state = ref.watch(_status(home));
    if (state.hasError) {
      return TextButton(
        onPressed: () => ref.invalidate(_status(home)),
        child: const Text('تعذّر فتح السجل المحلي. أعد المحاولة'),
      );
    }
    final s = state.value;
    if (s == null ||
        (s.ready && !s.paused && s.pending == 0 && s.conflicts.isEmpty)) {
      return const SizedBox.shrink();
    }
    final conflict = s.conflicts.isNotEmpty;
    final message = conflict
        ? 'تغييرات تحتاج مراجعة (${s.conflicts.length})'
        : !s.ready
        ? (s.paused
              ? 'اتصل بالإنترنت لتحميل السجل أول مرة'
              : 'جارٍ تحميل سجل البيت…')
        : s.pending > 0
        ? 'محفوظ على الجهاز · بانتظار المزامنة (${s.pending})'
        : 'المزامنة متوقفة · تعرض آخر نسخة محفوظة';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Icon(
            conflict
                ? Icons.warning_amber_rounded
                : s.paused
                ? Icons.cloud_off_outlined
                : Icons.sync,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: Theme.of(context).textTheme.bodySmall),
          ),
          if (conflict)
            TextButton(
              onPressed: () => _review(context, sync, s),
              child: const Text('مراجعة'),
            ),
          if (s.paused)
            IconButton(
              tooltip: 'إعادة المزامنة',
              onPressed: () => sync.retry(home),
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
    );
  }
}
