import '../../../core/currency.dart';

typedef Member = ({String id, String name});

class House {
  const House({
    required this.id,
    this.ownerId,
    this.currentMemberId,
    this.billingRevision = 0,
    required this.name,
    required this.inviteCode,
    required this.members,
    this.currency = Currency.turkish,
  });

  final Currency currency;
  final String id;
  // Both IDs refer to entries in members. Legacy houses use the account ID.
  final String? ownerId;
  final String? currentMemberId;
  final int billingRevision;
  final String name;
  final String inviteCode;
  final List<Member> members;
}
