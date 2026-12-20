import 'package:material_ui/material_ui.dart';

import '../../../core/midnight.dart';

enum HousePage { home, expenses, accounts }

class HouseDock extends StatelessWidget {
  const HouseDock({
    super.key,
    required this.page,
    required this.select,
    required this.onHouse,
    required this.onAdd,
  });
  final HousePage page;
  final ValueChanged<HousePage> select;
  final VoidCallback onHouse;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    Widget entry(String label, IconData icon, HousePage? target) {
      final active = page == target;
      final color = active ? context.ink.highlight : context.ink.text;
      final button = Pressable(
        selected: active,
        onTap: target == null ? onHouse : () => select(target),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 25, color: color),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      );
      return Expanded(
        child: target == null
            ? Tooltip(message: 'السكان ورمز الدعوة', child: button)
            : button,
      );
    }

    return SafeArea(
      top: false,
      child: Center(
        heightFactor: 1,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 648),
          margin: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(
            borderRadius: Midnight.dock,
            border: Border.all(color: context.ink.tile),
            color: context.ink.panel,
          ),
          child: Row(
            children: [
              entry('الرئيسية', Icons.home_outlined, HousePage.home),
              entry(
                'المصاريف',
                Icons.receipt_long_outlined,
                HousePage.expenses,
              ),
              Expanded(
                child: Center(
                  heightFactor: 1,
                  child: IconButton.filled(
                    tooltip: 'إضافة مصروف',
                    onPressed: onAdd,
                    style: IconButton.styleFrom(
                      backgroundColor: Midnight.accent,
                      foregroundColor: Midnight.white,
                      minimumSize: const Size.square(50),
                    ),
                    icon: const Icon(Icons.add, size: 30),
                  ),
                ),
              ),
              entry('الحسابات', Icons.menu_book_outlined, HousePage.accounts),
              entry('السكان', Icons.people_outline, null),
            ],
          ),
        ),
      ),
    );
  }
}
