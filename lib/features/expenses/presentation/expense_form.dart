import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/midnight.dart';

import '../../../core/currency.dart';
import '../domain/expense.dart';
import '../domain/money.dart';
import 'expense_form_view_model.dart';
import 'expenses_view_model.dart';

class ExpenseForm extends ConsumerStatefulWidget {
  const ExpenseForm({
    required this.payerId,
    required this.currency,
    required this.houseId,
    this.original,
    required this.members,
    required this.today,
    super.key,
  });

  final Currency currency;
  final String houseId;
  final Expense? original;
  final String payerId;
  final Map<String, String> members;
  final DateTime today;

  @override
  ConsumerState<ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends ConsumerState<ExpenseForm> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _description = TextEditingController();
  late final args = ExpenseFormArgs(
    payerId: widget.payerId,
    currency: widget.currency,
    today: widget.today,
    members: widget.members.keys,
    original: widget.original,
  );
  late final draftProvider = expenseFormProvider(args);
  late final actions = expenseActionsProvider((
    houseId: widget.houseId,
    userId: widget.payerId,
  ));
  @override
  void initState() {
    super.initState();
    if (widget.original case final old?) {
      _amount.text = decimalAmount(old.amount, widget.currency);
      _description.text = old.description;
    }
  }

  String _money(int value) =>
      '${decimalAmount(value, widget.currency)} ${widget.currency.symbol}';

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _chooseDate() async {
    final date = ref.read(draftProvider).date;
    final picked = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(1900),
      lastDate: date.isAfter(widget.today) ? date : widget.today,
    );
    if (mounted && picked != null) {
      ref.read(draftProvider.notifier).selectDate(picked);
    }
  }

  String _name(String id) => id == widget.payerId
      ? '${widget.members[id]} (أنت)'
      : widget.members[id] ?? 'ساكن سابق';

  Future<void> _preview() async {
    if (!_form.currentState!.validate()) return;
    final expense = ref
        .read(draftProvider.notifier)
        .preview(_amount.text, _description.text);
    if (expense == null) return;
    FocusScope.of(context).unfocus();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('معاينة التقسيم'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Text(
              expense.description,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(color: context.ink.highlight),
            ),
            Text(
              MaterialLocalizations.of(context).formatMediumDate(expense.date),
            ),
            Text('دفعتَ ${_money(expense.amount)}'),
            const Divider(),
            for (final entry in expense.shares.entries)
              Row(
                children: [
                  Expanded(child: Text(_name(entry.key))),
                  Text(_money(entry.value)),
                ],
              ),
            const Divider(),
            Text(
              'يرجع لك ${_money(expense.reimbursable)}',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(color: context.ink.highlight),
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('حفظ المصروف'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('رجوع'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    final saved = await ref.read(actions.notifier).save(expense);
    if (mounted && saved) {
      context.notifyUser(
        widget.original == null ? 'تمت إضافة المصروف' : 'تم تعديل المصروف',
      );
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final draft = ref.watch(draftProvider);
    final model = ref.watch(draftProvider.notifier);
    final action = ref.watch(actions);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.original == null ? 'إضافة مصروف' : 'تعديل المصروف'),
      ),
      body: action.isLoading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Form(
                    key: _form,
                    child: ListView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.all(20),
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.person_outline,
                              color: context.ink.highlight,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'دفع بواسطة ${_name(widget.payerId)}',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        TextFormField(
                          controller: _amount,
                          style: Theme.of(context).textTheme.headlineSmall,
                          textAlign: TextAlign.center,
                          textDirection: TextDirection.ltr,
                          textInputAction: TextInputAction.next,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          autovalidateMode: AutovalidateMode.onUserInteraction,
                          decoration: InputDecoration(
                            labelText: 'المبلغ (${widget.currency.code})',
                            suffixText: widget.currency.symbol,
                            suffixStyle: TextStyle(
                              color: context.ink.highlight,
                              fontWeight: FontWeight.bold,
                            ),
                            hintText: decimalAmount(0, widget.currency),
                            border: OutlineInputBorder(),
                          ),
                          validator: (text) => !model.validAmount(text ?? '')
                              ? _invalidAmount
                              : null,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _description,
                          maxLength: 100,
                          textInputAction: TextInputAction.done,
                          autovalidateMode: AutovalidateMode.onUserInteraction,
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.receipt_long_outlined),
                            labelText: 'الوصف',
                            hintText: 'مثلاً فاتورة الكهرباء',
                            border: OutlineInputBorder(),
                          ),
                          validator: (text) =>
                              !model.validDescription(text ?? '')
                              ? _missingDescription
                              : null,
                        ),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            Icons.calendar_today_outlined,
                            color: context.ink.highlight,
                          ),
                          title: const Text('تاريخ المصروف'),
                          subtitle: Text(
                            MaterialLocalizations.of(context)
                                .formatFullDate(draft.date),
                          ),
                          onTap: _chooseDate,
                        ),
                        const Divider(),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('المشاركون'),
                          trailing: TextButton(
                            onPressed: model.toggleAll,
                            child: Text(
                              model.allSelected ? 'إلغاء الكل' : 'اختيار الكل',
                            ),
                          ),
                        ),
                        for (final id in args.choices)
                          CheckboxListTile(
                            shape: const RoundedRectangleBorder(
                              borderRadius: Midnight.small,
                            ),
                            activeColor: context.ink.highlight,
                            value: draft.selected.contains(id),
                            title: Text(_name(id)),
                            onChanged: (checked) =>
                                model.select(id, checked == true),
                          ),
                        if (draft.selected.isEmpty)
                          Text(
                            'اختر مشاركاً واحداً على الأقل',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        const SizedBox(height: 16),
                        if (action.hasError)
                          Text(
                            'تعذر الحفظ. تحقق من الاتصال وعضوية المشاركين ثم أعد المحاولة.',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ListenableBuilder(
                          listenable: Listenable.merge([_amount, _description]),
                          builder: (_, _) {
                            final valid = model.canPreview(
                              _amount.text,
                              _description.text,
                            );
                            return FilledButton(
                              onPressed: valid ? _preview : null,
                              child: const Text('معاينة التقسيم'),
                            );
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

  String get _invalidAmount =>
      'أدخل مبلغاً موجباً حتى ${decimalAmount(999999999999999, widget.currency)} وبحد أقصى ${widget.currency.digits} منازل عشرية';
  static const _missingDescription = 'أدخل وصف المصروف';
}
