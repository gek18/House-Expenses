import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_controller.dart';
import 'auth_error_text.dart';

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _form = GlobalKey<FormState>();
  final _emailField = GlobalKey<FormFieldState<String>>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _creating = false;
  bool _hidePassword = true;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final email = _email.text.trim();
    await ref
        .read(authControllerProvider.notifier)
        .run(
          (auth) => _creating
              ? auth.createAccount(email, _password.text)
              : auth.signInWithEmail(email, _password.text),
        );
  }

  Future<void> _resetPassword() async {
    if (!_emailField.currentState!.validate()) return;
    final sent = await ref
        .read(authControllerProvider.notifier)
        .run((auth) => auth.sendPasswordReset(_email.text.trim()));
    if (!sent || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('إذا كان البريد مسجّلاً، ستصلك رسالة لتغيير كلمة السر.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final action = ref.watch(authControllerProvider);
    final controller = ref.read(authControllerProvider.notifier);
    final busy = action.isLoading;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              // Keeps the form readable on an iPad.
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _form,
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 16,
                    children: [
                      Text(
                        'مصاريف البيت',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      TextFormField(
                        key: _emailField,
                        controller: _email,
                        enabled: !busy,
                        textDirection: TextDirection.ltr,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        autocorrect: false,
                        autofillHints: const [AutofillHints.email],
                        decoration: const InputDecoration(
                          labelText: 'البريد الإلكتروني',
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) =>
                            RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                .hasMatch(value!.trim())
                            ? null
                            : 'اكتب بريداً إلكترونياً صحيحاً',
                      ),
                      TextFormField(
                        controller: _password,
                        enabled: !busy,
                        textDirection: TextDirection.ltr,
                        obscureText: _hidePassword,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _submit(),
                        autofillHints: [
                          _creating
                              ? AutofillHints.newPassword
                              : AutofillHints.password,
                        ],
                        decoration: InputDecoration(
                          labelText: 'كلمة السر',
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            tooltip: _hidePassword
                                ? 'إظهار كلمة السر'
                                : 'إخفاء كلمة السر',
                            icon: Icon(
                              _hidePassword
                                  ? Icons.visibility
                                  : Icons.visibility_off,
                            ),
                            onPressed: () =>
                                setState(() => _hidePassword = !_hidePassword),
                          ),
                        ),
                        validator: (value) => switch (value!.length) {
                          0 => 'اكتب كلمة السر',
                          < 6 when _creating => '6 أحرف على الأقل',
                          _ => null,
                        },
                      ),
                      if (action.hasError) AuthErrorText(action.error!),
                      FilledButton(
                        onPressed: busy ? null : _submit,
                        child: Text(_creating ? 'إنشاء حساب' : 'تسجيل الدخول'),
                      ),
                      if (busy)
                        const LinearProgressIndicator(
                          semanticsLabel: 'جارٍ التنفيذ',
                        ),
                      if (!_creating)
                        TextButton(
                          onPressed: busy ? null : _resetPassword,
                          child: const Text('نسيت كلمة السر؟'),
                        ),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => setState(() => _creating = !_creating),
                        child: Text(
                          _creating
                              ? 'لديك حساب؟ سجّل الدخول'
                              : 'ليس لديك حساب؟ أنشئ حساباً',
                        ),
                      ),
                      const Divider(),
                      OutlinedButton(
                        onPressed: busy
                            ? null
                            : () => controller.run(
                                (auth) => auth.signInWithGoogle(),
                              ),
                        child: const Text('المتابعة بحساب Google'),
                      ),
                      // Apple on Android needs a separate Apple Services ID.
                      if (defaultTargetPlatform == TargetPlatform.iOS)
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.black,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: busy
                              ? null
                              : () => controller.run(
                                  (auth) => auth.signInWithApple(),
                                ),
                          icon: const Icon(Icons.apple),
                          label: const Text('المتابعة بحساب Apple'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
