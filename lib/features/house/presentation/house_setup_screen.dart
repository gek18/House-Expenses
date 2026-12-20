import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/midnight.dart';

import '../../../core/currency.dart';
import 'currency_picker.dart';
import '../domain/invite_code.dart';
import 'house_view_model.dart';
import 'house_error_text.dart';

/// Create a house, or join one with a code from a housemate.
class HouseSetupScreen extends ConsumerStatefulWidget {
  const HouseSetupScreen({
    required this.userId,
    required this.onOpenAccount,
    super.key,
  });

  final String userId;
  final VoidCallback onOpenAccount;

  @override
  ConsumerState<HouseSetupScreen> createState() => _HouseSetupScreenState();
}

class _HouseSetupScreenState extends ConsumerState<HouseSetupScreen> {
  final _form = GlobalKey<FormState>();
  final _memberName = TextEditingController();
  final _houseName = TextEditingController();
  final _code = TextEditingController();
  bool _joining = false;
  Currency _currency = Currency.turkish;

  @override
  void dispose() {
    _memberName.dispose();
    _houseName.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final model = ref.read(houseViewModelProvider.notifier);
    if (_joining) {
      await model.join(
        userId: widget.userId,
        memberName: _memberName.text,
        code: _code.text,
      );
    } else {
      await model.create(
        userId: widget.userId,
        memberName: _memberName.text,
        houseName: _houseName.text,
        currency: _currency,
      );
    }
  }

  static String? _required(String? value) =>
      value!.trim().isEmpty ? 'هذا الحقل مطلوب' : null;

  @override
  Widget build(BuildContext context) {
    final action = ref.watch(houseViewModelProvider);
    final busy = action.isLoading;

    return Scaffold(
      appBar: AppBar(
        title: const Text('بيتك'),
        actions: [
          IconButton(
            tooltip: 'حسابي',
            icon: const Icon(Icons.account_circle_outlined),
            onPressed: widget.onOpenAccount,
          ),
        ],
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    Row(
                      children: [
                        const HouseMark(size: 32),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            _joining
                                ? 'اطلب رمز الدعوة من أحد السكان ثم أدخله هنا.'
                                : 'أنشئ بيتك واختر عملته، ثم شارك رمز الدعوة مع السكان.',
                            style: const TextStyle(color: Midnight.muted),
                          ),
                        ),
                      ],
                    ),
                    SegmentedButton<bool>(
                      expandedInsets: EdgeInsets.zero,
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: false, label: Text('بيت جديد')),
                        ButtonSegment(value: true, label: Text('عندي رمز')),
                      ],
                      selected: {_joining},
                      onSelectionChanged: busy
                          ? null
                          : (selected) => setState(() {
                              FocusScope.of(context).unfocus();
                              ref.invalidate(houseViewModelProvider);
                              _joining = selected.single;
                            }),
                    ),
                    TextFormField(
                      key: const Key('memberName'),
                      controller: _memberName,
                      enabled: !busy,
                      maxLength: 40,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.givenName],
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.person_outline),
                        labelText: 'اسمك',
                        helperText: 'يظهر لسكان البيت فقط',
                        border: OutlineInputBorder(),
                      ),
                      validator: _required,
                    ),
                    if (_joining)
                      TextFormField(
                        key: const Key('code'),
                        controller: _code,
                        enabled: !busy,
                        textDirection: TextDirection.ltr,
                        textCapitalization: TextCapitalization.characters,
                        autocorrect: false,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _submit(),
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.key_outlined),
                          labelText: 'رمز البيت',
                          helperText: 'اطلبه من أحد سكان البيت',
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) => parseInviteCode(value!) == null
                            ? 'الرمز 8 أحرف وأرقام إنجليزية'
                            : null,
                      )
                    else
                      TextFormField(
                        key: const Key('houseName'),
                        controller: _houseName,
                        enabled: !busy,
                        maxLength: 40,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _submit(),
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.home_outlined),
                          labelText: 'اسم البيت',
                          border: OutlineInputBorder(),
                        ),
                        validator: _required,
                      ),
                    if (!_joining)
                      OutlinedButton(
                        key: const Key('currency'),
                        onPressed: busy
                            ? null
                            : () async {
                                final picked = await showDialog<Currency>(
                                  context: context,
                                  builder: (_) =>
                                      CurrencyPicker(selected: _currency),
                                );
                                if (mounted && picked != null) {
                                  setState(() => _currency = picked);
                                }
                              },
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'عملة البيت · ${_currency.label}  ${_currency.code}  ${_currency.symbol}',
                              ),
                            ),
                            const Icon(Icons.expand_more),
                          ],
                        ),
                      ),
                    if (action.hasError) HouseErrorText(action.error!),
                    FilledButton(
                      onPressed: busy ? null : _submit,
                      child: Text(
                        busy
                            ? (_joining
                                  ? 'جارٍ الانضمام…'
                                  : 'جارٍ إنشاء البيت…')
                            : _joining
                            ? 'انضمام'
                            : 'إنشاء البيت',
                      ),
                    ),
                    if (busy)
                      const LinearProgressIndicator(
                        semanticsLabel: 'جارٍ التنفيذ',
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
