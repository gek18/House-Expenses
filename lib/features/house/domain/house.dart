import '../../../core/currency.dart';

typedef Member = ({String id, String name});

class House {
  const House({
    required this.id,
    required this.name,
    required this.inviteCode,
    required this.members,
    this.currency = Currency.turkish,
  });

  final Currency currency;
  final String id;
  final String name;
  final String inviteCode;
  final List<Member> members;
}
