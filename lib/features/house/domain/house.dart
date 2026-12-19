typedef Member = ({String id, String name});

class House {
  const House({
    required this.id,
    required this.name,
    required this.inviteCode,
    required this.members,
  });

  final String id;
  final String name;
  final String inviteCode;
  final List<Member> members;
}
