import 'package:material_ui/material_ui.dart';

import '../domain/auth_service.dart';

class AuthErrorText extends StatelessWidget {
  const AuthErrorText(this.error, {super.key});

  final Object error;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(switch (error) {
      AuthFailure.invalidCredentials =>
        'البريد الإلكتروني أو كلمة السر غير صحيحة.',
      AuthFailure.invalidEmail => 'البريد الإلكتروني غير صحيح.',
      AuthFailure.emailInUse =>
        'هذا البريد مسجّل من قبل. جرّب تسجيل الدخول أو طريقة دخول أخرى.',
      AuthFailure.weakPassword => 'كلمة السر ضعيفة. اختر كلمة أطول.',
      AuthFailure.network => 'لا يوجد اتصال بالإنترنت. حاول مرة أخرى.',
      AuthFailure.tooManyAttempts => 'محاولات كثيرة. انتظر قليلاً ثم حاول.',
      AuthFailure.disabled => 'هذا الحساب موقوف.',
      AuthFailure.unavailable => 'طريقة الدخول هذه غير متاحة حالياً.',
      _ => 'حدث خطأ. حاول مرة أخرى.',
    }, style: TextStyle(color: Theme.of(context).colorScheme.error)),
  );
}
