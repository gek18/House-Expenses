import 'package:material_ui/material_ui.dart';

import '../domain/house_repository.dart';

class HouseErrorText extends StatelessWidget {
  const HouseErrorText(this.error, {super.key});

  final Object error;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(switch (error) {
      HouseFailure.invalidCode => 'لا يوجد بيت بهذا الرمز. تأكد منه.',
      HouseFailure.alreadyMember =>
        'أنت عضو في بيت بالفعل. غادره أولاً للانضمام إلى بيت آخر.',
      HouseFailure.network => 'لا يوجد اتصال بالإنترنت. حاول مرة أخرى.',
      _ => 'حدث خطأ. حاول مرة أخرى.',
    }, style: TextStyle(color: Theme.of(context).colorScheme.error)),
  );
}
