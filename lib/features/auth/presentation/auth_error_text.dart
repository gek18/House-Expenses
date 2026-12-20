import 'package:material_ui/material_ui.dart';

import '../domain/auth_service.dart';

const passwordRequirements =
    '$minimumPasswordLength خانات على الأقل، منها حرف كبير (A) وحرف صغير (a) ورمز مثل ! أو @';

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
        'تعذّر إنشاء الحساب بهذه الطريقة. جرّب الدخول أو استعادة كلمة السر.',
      AuthFailure.unverified => 'لم يتأكد البريد بعد. افتح الرابط ثم أعد المحاولة.',
      AuthFailure.cleanupUnavailable =>
        'تعذّر الاتصال بخدمة حذف البيانات. لم يُحذف حسابك. حاول لاحقاً.',
      AuthFailure.appleRevocation =>
        'تعذّر تأكيد إلغاء تفويض Apple. لم يُحذف حسابك. أعد المحاولة.',
      AuthFailure.weakPassword => passwordRequirements,
      AuthFailure.network => 'لا يوجد اتصال بالإنترنت. حاول مرة أخرى.',
      AuthFailure.tooManyAttempts => 'محاولات كثيرة. انتظر قليلاً ثم حاول.',
      AuthFailure.disabled => 'هذا الحساب موقوف.',
      AuthFailure.unavailable => 'طريقة الدخول هذه غير متاحة حالياً.',
      _ => 'حدث خطأ. حاول مرة أخرى.',
    }, style: TextStyle(color: Theme.of(context).colorScheme.error)),
  );
}
