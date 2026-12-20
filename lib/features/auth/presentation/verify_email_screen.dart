import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/midnight.dart';
import '../../../core/settings.dart';
import 'account_screen.dart';
import 'auth_error_text.dart';
import 'auth_view_model.dart';

class VerifyEmailScreen extends ConsumerWidget {
  const VerifyEmailScreen({super.key, required this.email});

  final String email;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final action = ref.watch(authViewModelProvider);
    final model = ref.read(authViewModelProvider.notifier);
    return Scaffold(
      appBar: AppBar(
        actions: [
          SettingsButton(
            onAccount: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const AccountScreen()),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                spacing: 16,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(Icons.mark_email_unread_outlined,
                      color: context.ink.highlight, size: 52),
                  Text('أكّد بريدك الإلكتروني',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall),
                  Text(email, textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center),
                  const Text(
                    'افتح رابط التأكيد في بريدك للمتابعة إلى البيت. إذا لم تجد الرسالة، راجع البريد غير المرغوب فيه أو اطلب رابطاً جديداً.',
                    textAlign: TextAlign.center,
                  ),
                  if (action.hasError) AuthErrorText(action.error!),
                  if (action.isLoading) const LinearProgressIndicator(),
                  FilledButton(
                    onPressed: action.isLoading ? null : model.checkEmail,
                    child: const Text('أكّدت بريدي'),
                  ),
                  OutlinedButton(
                    onPressed: action.isLoading ? null : () async {
                      if (await model.resend() && context.mounted) {
                        context.notifyUser('أرسلنا رابط تأكيد جديداً');
                      }
                    },
                    child: const Text('إعادة إرسال رابط التأكيد'),
                  ),
                  TextButton(
                    onPressed: action.isLoading ? null : model.signOut,
                    child: const Text('تسجيل الخروج'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
