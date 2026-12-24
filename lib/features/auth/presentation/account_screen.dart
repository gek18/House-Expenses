import 'package:material_ui/material_ui.dart';

import '../../../core/midnight.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/auth_service.dart';
import 'auth_view_model.dart';
import 'auth_error_text.dart';

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    AppUser user,
  ) async {
    final needsPassword = user.method == SignInMethod.email;
    var password = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('حذف الحساب نهائياً؟'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            const Text(
              'حذف الحساب لا يلغي اشتراك المتجر. أوقف التجديد من المتجر أولًا إذا كان لديك اشتراك.',
            ),
            Text(
              ref.read(authServiceProvider) is EmailCodeAuth
                  ? 'بعد تأكيد هويتك يُحذف حسابك وتُزال عضويتك واسمك ومصاريفك الفردية. إذا كنت آخر ساكن يُحذف البيت وجميع بياناته فورًا. إذا بقي سكان، تبقى الحسابات المشتركة ويُستبدل وصف المصاريف التي سجّلتها.'
                  : 'بعد تأكيد هويتك يُحذف حساب الدخول نهائياً. تُجدول إزالة اسمك وعضويتك ومصاريفك الفردية ضمن التنظيف الأسبوعي، وقد يظل اسمك ظاهراً حتى اكتماله. تبقى مبالغ المصاريف المشتركة وتواريخها وحصصها، ويُستبدل معرّفك بآخر خاص بكل بيت وتُستبدل الأوصاف التي كتبتها.',
            ),
            if (needsPassword)
              TextField(
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                textDirection: TextDirection.ltr,
                onChanged: (value) => password = value,
                decoration: const InputDecoration(
                  labelText: 'كلمة السر للتأكيد',
                  border: OutlineInputBorder(),
                ),
              )
            else
              const Text('سنطلب منك تسجيل الدخول مرة أخرى للتأكيد.'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('حذف نهائي'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await ref.read(authViewModelProvider.notifier).deleteAccount(password);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProvider).value;
    final action = ref.watch(authViewModelProvider);
    final busy = action.isLoading || user == null;

    return Scaffold(
      appBar: AppBar(title: const Text('حسابي')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                if (action.isLoading)
                  const LinearProgressIndicator(semanticsLabel: 'جارٍ التنفيذ'),
                if (action.hasError)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: AuthErrorText(action.error!),
                  ),
                if (user != null) ...[
                  Panel(
                    child: Column(
                      children: [
                        const CircleAvatar(
                          radius: 31,
                          backgroundColor: Midnight.accent,
                          foregroundColor: Midnight.background,
                          child: Icon(Icons.person_outline, size: 36),
                        ),
                        const SizedBox(height: 12),
                        if (user.email case final email?)
                          Text(
                            email,
                            textDirection: TextDirection.ltr,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        Text(switch (user.method) {
                          SignInMethod.google => 'Google',
                          SignInMethod.apple => 'Apple',
                          SignInMethod.email => 'البريد الإلكتروني',
                        }, style: TextStyle(color: context.ink.secondary)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                ListTile(
                  enabled: !busy,
                  leading: const Icon(Icons.logout),
                  title: const Text('تسجيل الخروج'),
                  onTap: () =>
                      ref.read(authViewModelProvider.notifier).signOut(),
                ),
                ListTile(
                  enabled: !busy,
                  leading: const Icon(Icons.delete_outline),
                  textColor: Theme.of(context).colorScheme.error,
                  iconColor: Theme.of(context).colorScheme.error,
                  title: const Text('حذف الحساب'),
                  onTap: () => _delete(context, ref, user!),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
