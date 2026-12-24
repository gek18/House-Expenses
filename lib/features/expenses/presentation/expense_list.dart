import 'package:material_ui/material_ui.dart';

import '../../../core/midnight.dart';
import '../../../services/ads.dart';
import '../domain/expense.dart';
import 'expense_filter.dart';
import 'dashboard.dart';

class ExpenseList extends StatefulWidget {
  const ExpenseList({
    super.key,
    required this.items,
    required this.userId,
    required this.members,
    required this.row,
  });
  final List<Expense> items;
  final String userId;
  final Map<String, String> members;
  final Widget Function(Expense) row;
  @override
  State<ExpenseList> createState() => _ExpenseListState();
}

class _ExpenseListState extends State<ExpenseList> {
  final _search = TextEditingController();
  var _filter = ExpenseFilter.all;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const Center(child: EmptyExpenses());
    final results = _filter.apply(
      widget.items,
      _search.text,
      widget.userId,
      widget.members,
    );
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'الوصف أو اسم الدافع',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'مسح البحث',
                              onPressed: () => setState(_search.clear),
                              icon: const Icon(Icons.close),
                            ),
                    ),
                  ),
                ),
                PopupMenuButton<ExpenseFilter>(
                  tooltip: 'تصفية المصاريف',
                  initialValue: _filter,
                  onSelected: (value) => setState(() => _filter = value),
                  icon: Icon(
                    Icons.tune,
                    color: _filter == ExpenseFilter.all
                        ? context.ink.text
                        : context.ink.highlight,
                  ),
                  itemBuilder: (_) => [
                    for (final option in ExpenseFilter.values)
                      CheckedPopupMenuItem(
                        value: option,
                        checked: option == _filter,
                        child: Text(option.label),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (_filter != ExpenseFilter.all)
          SliverToBoxAdapter(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: InputChip(
                  label: Text(_filter.label),
                  onDeleted: () => setState(() => _filter = ExpenseFilter.all),
                ),
              ),
            ),
          ),
        if (results.isEmpty)
          SliverToBoxAdapter(
            child: Column(
              children: [
                const SizedBox(height: 24),
                const Text('لا توجد مصاريف مطابقة'),
                TextButton(
                  onPressed: () => setState(() {
                    _search.clear();
                    _filter = ExpenseFilter.all;
                  }),
                  child: const Text('عرض كل المصاريف'),
                ),
              ],
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.separated(
              itemCount: results.length,
              itemBuilder: (_, i) {
                final row = widget.row(results[i]);
                if (i != 7 && i != 22 && i != 37) return row;
                return Column(children: [row, const AdSlot(native: true)]);
              },
              separatorBuilder: (_, _) => const Divider(height: 1),
            ),
          ),
      ],
    );
  }
}
