import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_name.dart';
import '../../../core/midnight.dart';
import '../domain/auth_service.dart';
import 'auth_error_text.dart';
import 'auth_view_model.dart';

enum _Step { login, register, recover, sent, verify, changePassword }

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _email = TextEditingController();
  var _step = _Step.login;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _open(_Step step) {
    FocusManager.instance.primaryFocus?.unfocus();
    ref.invalidate(authViewModelProvider);
    setState(() => _step = step);
  }

  @override
  Widget build(BuildContext context) {
    final busy = ref.watch(authViewModelProvider.select((s) => s.isLoading));
    final login = _step == _Step.login;
    void back() => _open(_Step.login);
    return PopScope(
      canPop: login,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !busy && !login) back();
      },
      child: Scaffold(
        appBar: login
            ? null
            : AppBar(
                leading: IconButton(
                  tooltip: 'العودة لتسجيل الدخول',
                  icon: const BackButtonIcon(),
                  onPressed: busy ? null : back,
                ),
                title: const Text(appName),
              ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              key: ValueKey(_step),
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: _step == _Step.verify || _step == _Step.changePassword
                    ? _EmailCodeForm(
                        email: _email.text.trim(),
                        recovery: _step == _Step.changePassword,
                        back: back,
                      )
                    : _step == _Step.sent
                    ? _ResetConfirmation(
                        email: _email.text.trim(),
                        back: back,
                        edit: () => _open(_Step.recover),
                      )
                    : _AuthForm(step: _step, email: _email, open: _open),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AuthForm extends ConsumerStatefulWidget {
  const _AuthForm({
    required this.step,
    required this.email,
    required this.open,
  });
  final _Step step;
  final TextEditingController email;
  final ValueChanged<_Step> open;

  @override
  ConsumerState<_AuthForm> createState() => _AuthFormState();
}

class _AuthFormState extends ConsumerState<_AuthForm> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  bool get creating => widget.step == _Step.register;
  bool get recovering => widget.step == _Step.recover;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (ref.read(authViewModelProvider).isLoading ||
        !_form.currentState!.validate()) {
      return;
    }
    FocusScope.of(context).unfocus();
    final model = ref.read(authViewModelProvider.notifier);
    final codes = ref.read(authServiceProvider) is EmailCodeAuth;
    if (recovering) {
      final sent = await model.resetPassword(widget.email.text);
      if (mounted && sent) {
        widget.open(codes ? _Step.changePassword : _Step.sent);
      }
    } else {
      final ok = await model.submitEmail(
        widget.email.text,
        _password.text,
        creating: creating,
      );
      if (mounted &&
          codes &&
          ((ok && creating) ||
              ref.read(authViewModelProvider).error ==
                  AuthFailure.unverified)) {
        widget.open(_Step.verify);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final action = ref.watch(authViewModelProvider);
    final controller = ref.read(authViewModelProvider.notifier);
    final busy = action.isLoading;
    final login = widget.step == _Step.login;
    final codes = ref.watch(authServiceProvider) is EmailCodeAuth;
    final (title, subtitle, button) = switch (widget.step) {
      _Step.register => (
        'حساب جديد',
        'أنشئ حسابك في «$appName» لتشارك المصاريف مع زملائك.',
        'إنشاء حساب',
      ),
      _Step.recover => (
        'استعادة كلمة السر',
        codes
            ? 'أدخل بريد حسابك لنرسل لك رمزًا لاختيار كلمة سر جديدة.'
            : 'أدخل بريد حسابك لنرسل لك رابطاً لاختيار كلمة سر جديدة.',
        codes ? 'إرسال رمز الاستعادة' : 'إرسال رابط الاستعادة',
      ),
      _Step.login => ('حساب المصاريف صار أسهل', '', 'تسجيل الدخول'),
      _ => throw StateError('Confirmation has no form'),
    };
    final heading = Text(
      title,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.headlineMedium,
      maxLines: login ? 1 : null,
    );
    return Form(
      key: _form,
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            if (login)
              const Center(child: HouseMark(size: 52))
            else
              Icon(
                creating
                    ? Icons.person_add_alt_1_outlined
                    : Icons.lock_reset_outlined,
                color: Midnight.accent,
                size: 52,
              ),
            Semantics(
              header: true,
              child: login
                  ? FittedBox(fit: BoxFit.scaleDown, child: heading)
                  : heading,
            ),
            if (!login)
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(color: context.ink.secondary),
              ),
            TextFormField(
              controller: widget.email,
              enabled: !busy,
              textDirection: TextDirection.ltr,
              keyboardType: TextInputType.emailAddress,
              textInputAction: recovering
                  ? TextInputAction.done
                  : TextInputAction.next,
              onFieldSubmitted: recovering ? (_) => _submit() : null,
              autocorrect: false,
              autofillHints: const [AutofillHints.email],
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.mail_outline),
                labelText: 'البريد الإلكتروني',
              ),
              validator: (value) =>
                  RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value!.trim())
                  ? null
                  : 'اكتب بريداً إلكترونياً صحيحاً',
            ),
            if (!recovering)
              _PasswordField(
                controller: _password,
                creating: creating,
                busy: busy,
                submit: _submit,
              ),
            if (creating)
              _PasswordField(
                creating: true,
                busy: busy,
                submit: _submit,
                match: _password,
              ),
            if (action.hasError) AuthErrorText(action.error!),
            FilledButton(
              onPressed: busy ? null : _submit,
              child: Text(
                busy
                    ? (recovering
                          ? 'جارٍ الإرسال…'
                          : creating
                          ? 'جارٍ إنشاء الحساب…'
                          : 'جارٍ تسجيل الدخول…')
                    : button,
              ),
            ),
            if (busy)
              const LinearProgressIndicator(semanticsLabel: 'جارٍ التنفيذ'),
            if (login) ...[
              TextButton(
                onPressed: busy ? null : () => widget.open(_Step.recover),
                child: const Text('نسيت كلمة السر؟'),
              ),
              TextButton(
                onPressed: busy ? null : () => widget.open(_Step.register),
                child: const Text('ليس لديك حساب؟ أنشئ حساباً'),
              ),
            ] else
              TextButton(
                onPressed: busy ? null : () => widget.open(_Step.login),
                child: Text(
                  creating
                      ? 'لديك حساب؟ سجّل الدخول'
                      : 'العودة إلى تسجيل الدخول',
                ),
              ),
            if (!recovering) ...[
              const Divider(),
              OutlinedButton(
                onPressed: busy ? null : controller.signInWithGoogle,
                child: const Text('المتابعة بحساب Google'),
              ),
              if (defaultTargetPlatform == TargetPlatform.iOS)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.black,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: busy ? null : controller.signInWithApple,
                  icon: const Icon(Icons.apple),
                  label: const Text('المتابعة بحساب Apple'),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmailCodeForm extends ConsumerStatefulWidget {
  const _EmailCodeForm({
    required this.email,
    required this.recovery,
    required this.back,
  });
  final String email;
  final bool recovery;
  final VoidCallback back;
  @override
  ConsumerState<_EmailCodeForm> createState() => _EmailCodeFormState();
}

class _EmailCodeFormState extends ConsumerState<_EmailCodeForm> {
  final form = GlobalKey<FormState>();
  final code = TextEditingController();
  final password = TextEditingController();
  @override
  void dispose() {
    code.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (ref.read(authViewModelProvider).isLoading ||
        !form.currentState!.validate()) {
      return;
    }
    FocusScope.of(context).unfocus();
    final model = ref.read(authViewModelProvider.notifier);
    if (widget.recovery) {
      final ok = await model.recover(widget.email, code.text, password.text);
      if (mounted && ok) {
        context.notifyUser(
          'تم تغيير كلمة السر. سجّل الدخول بكلمة السر الجديدة.',
        );
        widget.back();
      }
    } else {
      await model.confirmEmail(widget.email, code.text);
    }
  }

  Future<void> resend() async {
    final model = ref.read(authViewModelProvider.notifier);
    final ok = await (widget.recovery
        ? model.resetPassword(widget.email)
        : model.resend());
    if (mounted && ok) {
      code.clear();
      context.notifyUser('تحقّق من بريدك للحصول على الرمز الجديد.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final action = ref.watch(authViewModelProvider);
    final busy = action.isLoading;
    return Form(
      key: form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          const Icon(
            Icons.mark_email_unread_outlined,
            size: 52,
            color: Midnight.accent,
          ),
          Text(
            widget.recovery ? 'تعيين كلمة سر جديدة' : 'تأكيد البريد الإلكتروني',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          Text(
            widget.email,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.center,
          ),
          const Text(
            'أدخل رمز التحقق من الرسالة. إذا لم يصلك، راجع البريد غير المرغوب فيه أو اطلب رمزًا جديدًا.',
          ),
          TextFormField(
            controller: code,
            enabled: !busy,
            keyboardType: TextInputType.number,
            textDirection: TextDirection.ltr,
            autocorrect: false,
            autofillHints: const [AutofillHints.oneTimeCode],
            decoration: const InputDecoration(labelText: 'رمز التحقق'),
            validator: (v) => RegExp(r'^\d{6,10}$').hasMatch(v?.trim() ?? '')
                ? null
                : 'أدخل رمز التحقق كاملًا',
            onFieldSubmitted: widget.recovery ? null : (_) => submit(),
          ),
          if (widget.recovery) ...[
            _PasswordField(
              controller: password,
              creating: true,
              busy: busy,
              submit: submit,
            ),
            _PasswordField(
              match: password,
              creating: true,
              busy: busy,
              submit: submit,
            ),
          ],
          if (action.hasError) AuthErrorText(action.error!),
          if (busy) const LinearProgressIndicator(),
          FilledButton(
            onPressed: busy ? null : submit,
            child: Text(widget.recovery ? 'حفظ كلمة السر' : 'تأكيد البريد'),
          ),
          TextButton(
            onPressed: busy ? null : resend,
            child: const Text('إعادة إرسال الرمز'),
          ),
          TextButton(
            onPressed: busy ? null : widget.back,
            child: const Text('العودة لتسجيل الدخول'),
          ),
        ],
      ),
    );
  }
}

class _PasswordField extends ConsumerStatefulWidget {
  const _PasswordField({
    required this.creating,
    required this.busy,
    required this.submit,
    this.controller,
    this.match,
  });
  final bool creating, busy;
  final VoidCallback submit;
  final TextEditingController? controller, match;
  @override
  ConsumerState<_PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends ConsumerState<_PasswordField> {
  bool hidden = true;
  @override
  Widget build(BuildContext context) {
    final confirm = widget.match != null;
    final next = widget.creating && !confirm;
    final requireDigit = ref.watch(authServiceProvider) is EmailCodeAuth;
    final requirements = requireDigit
        ? supabasePasswordRequirements
        : passwordRequirements;
    return TextFormField(
      controller: widget.controller,
      enabled: !widget.busy,
      textDirection: TextDirection.ltr,
      obscureText: hidden,
      enableSuggestions: false,
      autocorrect: false,
      textInputAction: next ? TextInputAction.next : TextInputAction.done,
      onFieldSubmitted: next ? null : (_) => widget.submit(),
      autofillHints: [
        widget.creating ? AutofillHints.newPassword : AutofillHints.password,
      ],
      decoration: InputDecoration(
        prefixIcon: const Icon(Icons.lock_outline),
        labelText: confirm ? 'تأكيد كلمة السر' : 'كلمة السر',
        helperText: next ? requirements : null,
        helperMaxLines: 5,
        errorMaxLines: 5,
        suffixIcon: IconButton(
          tooltip: hidden ? 'إظهار كلمة السر' : 'إخفاء كلمة السر',
          icon: Icon(hidden ? Icons.visibility : Icons.visibility_off),
          onPressed: () => setState(() => hidden = !hidden),
        ),
      ),
      validator: (value) {
        if (value == null || value.isEmpty) {
          return confirm ? 'أكّد كلمة السر' : 'اكتب كلمة السر';
        }
        if (confirm && value != widget.match!.text) {
          return 'كلمتا السر غير متطابقتين';
        }
        if (next && !isValidNewPassword(value, requireDigit: requireDigit)) {
          return requirements;
        }
        return null;
      },
    );
  }
}

class _ResetConfirmation extends StatelessWidget {
  const _ResetConfirmation({
    required this.email,
    required this.back,
    required this.edit,
  });
  final String email;
  final VoidCallback back, edit;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 16,
    children: [
      const Icon(
        Icons.mark_email_read_outlined,
        size: 58,
        color: Midnight.accent,
      ),
      Semantics(
        liveRegion: true,
        header: true,
        child: Text(
          'تحقّق من بريدك',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
      ),
      Text(
        email,
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
      ),
      Text(
        'إذا كان هذا البريد مسجّلاً، ستصلك رسالة برابط تغيير كلمة السر. تفقّد مجلد الرسائل غير المرغوب فيها أيضاً.',
        textAlign: TextAlign.center,
        style: TextStyle(color: context.ink.secondary),
      ),
      FilledButton(
        onPressed: back,
        child: const Text('العودة إلى تسجيل الدخول'),
      ),
      TextButton(onPressed: edit, child: const Text('تعديل البريد الإلكتروني')),
    ],
  );
}
