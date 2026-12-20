import '../domain/expense.dart';

enum ExpenseFilter {
  all('كل المصاريف'),
  paid('دفعتها أنا'),
  shared('ضمن حصتي');

  const ExpenseFilter(this.label);
  final String label;

  List<Expense> apply(
    List<Expense> items,
    String query,
    String userId,
    Map<String, String> members,
  ) {
    final needle = _normalize(query);
    if (needle.isEmpty && this == all) return items;
    return items
        .where((bill) {
          if (this == paid && bill.payerId != userId) return false;
          if (this == shared && !bill.participantIds.contains(userId)) {
            return false;
          }
          return needle.isEmpty ||
              _normalize(bill.description).contains(needle) ||
              _normalize(members[bill.payerId] ?? 'ساكن سابق').contains(needle);
        })
        .toList(growable: false);
  }

  static String _normalize(String value) => value
      .trim()
      .toLowerCase()
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .replaceAll(RegExp('[ـً-ْ]'), '');
}
