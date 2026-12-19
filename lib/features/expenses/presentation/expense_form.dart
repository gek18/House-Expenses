import 'package:material_ui/material_ui.dart';

import '../../../core/currency.dart';
import '../domain/expense.dart';
import '../domain/money.dart';

class ExpenseForm extends StatefulWidget {
  const ExpenseForm({
    required this.payerId,
    required this.currency,
    required this.save,
    this.original,
    required this.members,
    required this.today,
    super.key,
  });

  final Currency currency;
  final Future<void> Function(Expense) save;
  final Expense? original;
  final String payerId;
  final Map<String, String> members;
  final DateTime today;

  @override
  State<ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<ExpenseForm> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _description = TextEditingController();
  late final _selected =
      (widget.original?.participantIds ?? widget.members.keys).toSet();
  bool _saving = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    if (widget.original case final old?) {
      _amount.text = decimalAmount(old.amount, widget.currency);
      _description.text = old.description;
      _date = old.date;
    }
  }

  String _money(int value) =>
      '${decimalAmount(value, widget.currency)} ${widget.currency.symbol}';
  late DateTime _date = DateUtils.dateOnly(widget.today);

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _chooseDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(1900),
      lastDate: _date.isAfter(widget.today) ? _date : widget.today,
    );
    if (mounted && picked != null) setState(() => _date = picked);
  }

  String _name(String id) => id == widget.payerId
      ? '${widget.members[id]} (أنت)'
      : widget.members[id] ?? 'ساكن سابق';

  Future<void> _preview() async {
    if (!_form.currentState!.validate() || _selected.isEmpty) return;
    FocusScope.of(context).unfocus();
    final expense = Expense(
      id: widget.original?.id ?? '',
      description: _description.text.trim(),
      amount: parseMinorUnits(_amount.text, widget.currency)!,
      date: _date,
      payerId: widget.payerId,
      participantIds: _selected,
    );
    final shares = expense.shares;
    final due = expense.amount - (shares[widget.payerId] ?? 0);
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
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              MaterialLocalizations.of(context).formatMediumDate(expense.date),
            ),
            Text('دفعتَ ${_money(expense.amount)}'),
            const Divider(),
            for (final entry in shares.entries)
              Row(
                children: [
                  Expanded(child: Text(_name(entry.key))),
                  Text(_money(entry.value)),
                ],
              ),
            const Divider(),
            Text(
              'يرجع لك ${_money(due)}',
              style: Theme.of(context).textTheme.titleMedium,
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
    if (!mounted || confirmed != true || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.save(expense);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error =
              'تعذر الحفظ. تحقق من الاتصال وعضوية المشاركين ثم أعد المحاولة.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final choices = {
      ...widget.members.keys,
      ...?widget.original?.participantIds,
    };
    final all = _selected.containsAll(choices);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.original == null ? 'إضافة مصروف' : 'تعديل المصروف'),
      ),
      body: _saving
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
                        Text('دفع بواسطة ${_name(widget.payerId)}'),
                        const SizedBox(height: 20),
                        TextFormField(
                          controller: _amount,
                          textDirection: TextDirection.ltr,
                          textInputAction: TextInputAction.next,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          autovalidateMode: AutovalidateMode.onUserInteraction,
                          decoration: InputDecoration(
                            labelText: 'المبلغ (${widget.currency.code})',
                            suffixText: widget.currency.symbol,
                            hintText: decimalAmount(0, widget.currency),
                            border: OutlineInputBorder(),
                          ),
                          validator: (text) =>
                              parseMinorUnits(text ?? '', widget.currency) ==
                                  null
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
                            labelText: 'الوصف',
                            hintText: 'مثلاً فاتورة الكهرباء',
                            border: OutlineInputBorder(),
                          ),
                          validator: (text) => (text ?? '').trim().isEmpty
                              ? _missingDescription
                              : null,
                        ),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.calendar_today),
                          title: const Text('تاريخ المصروف'),
                          subtitle: Text(
                            MaterialLocalizations.of(context)
                                .formatFullDate(_date),
                          ),
                          onTap: _chooseDate,
                        ),
                        const Divider(),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('المشاركون'),
                          trailing: TextButton(
                            onPressed: () => setState(() {
                              if (all) {
                                _selected.clear();
                              } else {
                                _selected.addAll(choices);
                              }
                            }),
                            child: Text(all ? 'إلغاء الكل' : 'اختيار الكل'),
                          ),
                        ),
                        for (final id in choices)
                          CheckboxListTile(
                            value: _selected.contains(id),
                            title: Text(_name(id)),
                            onChanged: (checked) => setState(() {
                              if (checked == true) {
                                _selected.add(id);
                              } else {
                                _selected.remove(id);
                              }
                            }),
                          ),
                        if (_selected.isEmpty)
                          Text(
                            'اختر مشاركاً واحداً على الأقل',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        const SizedBox(height: 16),
                        if (_error != null)
                          Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ListenableBuilder(
                          listenable: Listenable.merge([_amount, _description]),
                          builder: (_, _) {
                            final valid =
                                _selected.isNotEmpty &&
                                parseMinorUnits(
                                      _amount.text,
                                      widget.currency,
                                    ) !=
                                    null &&
                                _description.text.trim().isNotEmpty;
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
