/// One payment made by one housemate.
class Expense {
  Expense({
    required this.id,
    this.version = 0,
    this.creationId,
    required this.description,
    required this.payerId,
    required this.amount,
    required this.date,
    required Iterable<String> participantIds,
  }) : participantIds = _ordered(participantIds) {
    if (amount <= 0) throw ArgumentError.value(amount, 'amount');
    if (this.participantIds.isEmpty) {
      throw ArgumentError.value(participantIds, 'participantIds');
    }
  }

  static List<String> _ordered(Iterable<String> participants) {
    final ids = participants.toSet().toList();
    // Cleanup replaces a deleted UID in its original rounding position.
    if (!ids.any((id) => id.startsWith('former:'))) ids.sort();
    return List.unmodifiable(ids);
  }

  final String id;
  // Version shown to the author, never replaced by a more recent read on save.
  final int version;
  // Reuse this ID when the same draft is retried after a lost response.
  final String? creationId;
  final String description;
  final String payerId;

  /// In the currency's smallest unit, because doubles lose money.
  final int amount;
  final DateTime date;

  /// Who shares the cost. For a whole-house expense, the members at that time,
  /// so old expenses stay correct when someone moves in or out.
  /// The payer is absent when they only paid on behalf of others.
  final List<String> participantIds;

  int get reimbursable => amount - (shareOf(payerId) ?? 0);

  /// Null means absent. A participant can legitimately have a zero share.
  int? shareOf(String id) {
    final index = participantIds.indexOf(id);
    return index < 0 ? null : _shareAt(index);
  }

  int _shareAt(int index) {
    final count = participantIds.length;
    return amount ~/ count + (index < amount % count ? 1 : 0);
  }

  /// Each participant's share. Units that do not divide evenly go one each to
  /// the first ids, so the shares always add up to [amount].
  Map<String, int> get shares => {
    for (final (i, id) in participantIds.indexed) id: _shareAt(i),
  };
}
