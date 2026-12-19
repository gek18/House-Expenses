import 'package:material_ui/material_ui.dart';

import '../../../core/midnight.dart';

import '../../../core/currency.dart';

class CurrencyPicker extends StatefulWidget {
  const CurrencyPicker({required this.selected, super.key});
  final Currency selected;

  @override
  State<CurrencyPicker> createState() => _CurrencyPickerState();
}

class _CurrencyPickerState extends State<CurrencyPicker> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final matches = Currency.values.where((c) => c.matches(query)).toList();
    return Dialog(
      child: SizedBox(
        width: 440,
        height: 520,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'اسم العملة أو البلد أو الرمز',
                  border: OutlineInputBorder(),
                ),
                onChanged: (s) => setState(() => query = s),
                onSubmitted: (_) {
                  if (matches.length == 1) {
                    Navigator.pop(context, matches.single);
                  }
                },
              ),
            ),
            Expanded(
              child: matches.isEmpty
                  ? const Center(child: Text('لا توجد عملة مطابقة'))
                  : ListView(
                      key: ValueKey(query),
                      children: [
                        for (final c in matches)
                          ListTile(
                            selected: c == widget.selected,
                            selectedTileColor: context.ink.tile,
                            shape: const RoundedRectangleBorder(
                              borderRadius: Midnight.small,
                            ),
                            leading: Text(
                              c.symbol,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            title: Text(c.label),
                            trailing: Text(c.code),
                            onTap: () => Navigator.pop(context, c),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
