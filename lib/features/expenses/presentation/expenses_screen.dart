import 'package:material_ui/material_ui.dart';

class ExpensesScreen extends StatelessWidget {
  const ExpensesScreen({
    required this.houseName,
    required this.onOpenHouse,
    required this.onOpenAccount,
    super.key,
  });

  final String houseName;
  final VoidCallback onOpenHouse;
  final VoidCallback onOpenAccount;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(houseName),
      actions: [
        IconButton(
          tooltip: 'السكان ورمز الدعوة',
          icon: const Icon(Icons.group),
          onPressed: onOpenHouse,
        ),
        IconButton(
          tooltip: 'حسابي',
          icon: const Icon(Icons.account_circle),
          onPressed: onOpenAccount,
        ),
      ],
    ),
    body: const Center(child: Text('لا توجد مصاريف بعد')),
  );
}
