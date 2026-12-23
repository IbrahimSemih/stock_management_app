import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/auth_provider.dart';
import '../../utils/app_theme.dart';
import '../../utils/constants.dart';
import '../../utils/session.dart';
import '../../widgets/password_field.dart';
import '../../widgets/ui.dart';
import '../../widgets/motion.dart';
import '../../widgets/press_button.dart';
import 'splash_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  late final _termsTap = TapGestureRecognizer()
    ..onTap = () => launchUrl(Uri.parse(AppConstants.termsOfServiceUrl));
  late final _privacyTap = TapGestureRecognizer()
    ..onTap = () => launchUrl(Uri.parse(AppConstants.privacyPolicyUrl));
  bool _isLogin = true;
  bool _busy = false;
  bool _accepted = false;
  bool _termsMissing = false;
  String? _errorKey;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    _termsTap.dispose();
    _privacyTap.dispose();
    super.dispose();
  }

  String? _emailError(String? v) {
    final email = v?.trim() ?? '';
    if (email.isEmpty) return context.tr('please_enter_email');
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)
        ? null
        : context.tr('invalid_email');
  }

  Future<void> _submit() async {
    final termsMissing = !_isLogin && !_accepted;
    setState(() {
      _errorKey = null;
      _termsMissing = termsMissing;
    });
    if (!_formKey.currentState!.validate() || termsMissing) return;

    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    clearAllData(context);
    final auth = context.read<AuthProvider>();
    final email = _email.text.trim();
    final ok = _isLogin
        ? await auth.signInWithEmailPassword(email, _password.text)
        : await auth.registerWithEmailPassword(
            email,
            _password.text,
            _name.text.trim(),
          );
    if (!mounted) return;
    if (!ok) {
      return setState(() {
        _busy = false;
        _errorKey = auth.errorMessage ?? 'error_generic';
      });
    }
    await loadAllData(context);
    if (mounted) {
      Navigator.pushReplacementNamed(context, AppConstants.routeDashboard);
    }
  }

  Future<void> _resetPassword() async {
    final auth = context.read<AuthProvider>();
    final email = await promptText(
      context,
      title: context.tr('reset_password'),
      label: context.tr('email'),
      action: context.tr('send'),
      initial: _email.text.trim(),
      keyboardType: TextInputType.emailAddress,
    );
    if (email == null || !mounted) return;
    final invalid = _emailError(email);
    if (invalid != null) return showMessage(context, invalid, error: true);
    final ok = await auth.resetPassword(email);
    if (!mounted) return;
    showMessage(
      context,
      context.tr(
        ok ? 'check_email_instructions' : auth.errorMessage ?? 'error_generic',
      ),
      error: !ok,
    );
  }

  @override
  Widget build(BuildContext context) {
    const space = SizedBox(height: Gap.l);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Gap.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              // Kayıt alanları ve hata kutusu yerini açarak gelir.
              child: AnimatedSize(
                duration: Motion.base,
                curve: Motion.curve,
                alignment: Alignment.topCenter,
                child: Form(
                  key: _formKey,
                  child: AutofillGroup(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: AppMark(),
                        ),
                        const SizedBox(height: Gap.xl),
                        Text(
                          context.tr(_isLogin ? 'login' : 'create_account'),
                          style: context.t.headlineMedium,
                        ),
                        const SizedBox(height: Gap.xs),
                        Text(
                          context.tr(
                            _isLogin ? 'login_subtitle' : 'register_subtitle',
                          ),
                          style: context.t.bodyMedium!.copyWith(
                            color: context.c.inkMuted,
                          ),
                        ),
                        const SizedBox(height: Gap.xl),
                        if (!_isLogin) ...[
                          TextFormField(
                            autovalidateMode:
                                AutovalidateMode.onUserInteractionIfError,
                            controller: _name,
                            textCapitalization: TextCapitalization.words,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.name],
                            decoration: InputDecoration(
                              labelText: context.tr('full_name'),
                            ),
                            validator: (v) => v == null || v.trim().isEmpty
                                ? context.tr('please_enter_name')
                                : null,
                          ),
                          space,
                        ],
                        TextFormField(
                          autovalidateMode:
                              AutovalidateMode.onUserInteractionIfError,
                          controller: _email,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          autocorrect: false,
                          autofillHints: const [AutofillHints.email],
                          decoration: InputDecoration(
                            labelText: context.tr('email'),
                          ),
                          validator: _emailError,
                        ),
                        space,
                        PasswordField(
                          controller: _password,
                          label: context.tr('password'),
                          isNew: !_isLogin,
                          onSubmitted: _isLogin ? _submit : null,
                          validator: (v) {
                            if (v == null || v.isEmpty) {
                              return context.tr('please_enter_password');
                            }
                            return v.length < 6
                                ? context.tr('invalid_password')
                                : null;
                          },
                        ),
                        if (_isLogin)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: _busy ? null : _resetPassword,
                              child: Text(context.tr('forgot_password')),
                            ),
                          )
                        else ...[
                          space,
                          PasswordField(
                            controller: _confirm,
                            label: context.tr('confirm_password'),
                            isNew: true,
                            onSubmitted: _submit,
                            validator: (v) => v == _password.text
                                ? null
                                : context.tr('passwords_do_not_match'),
                          ),
                          const SizedBox(height: Gap.s),
                          _terms(),
                          const SizedBox(height: Gap.s),
                        ],
                        if (_errorKey != null)
                          Semantics(
                            liveRegion: true,
                            child: Container(
                              margin: const EdgeInsets.only(bottom: Gap.m),
                              padding: const EdgeInsets.all(Gap.m),
                              decoration: BoxDecoration(
                                color: context.c.dangerSoft,
                                borderRadius: BorderRadius.circular(
                                  Radii.control,
                                ),
                              ),
                              child: Text(
                                context.tr(_errorKey!),
                                style: context.t.bodyMedium!.copyWith(
                                  color: context.c.danger,
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: Gap.xs),
                        PressButton(
                          onPressed: _submit,
                          phase: _busy ? PressPhase.busy : PressPhase.idle,
                          label: context.tr(
                            _isLogin ? 'login' : 'create_account',
                          ),
                        ),
                        const SizedBox(height: Gap.l),
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              context.tr(
                                _isLogin
                                    ? 'no_account_prompt'
                                    : 'have_account_prompt',
                              ),
                              style: context.t.bodyMedium,
                            ),
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => setState(() {
                                      _isLogin = !_isLogin;
                                      _errorKey = null;
                                      _termsMissing = false;
                                      _formKey.currentState!.reset();
                                    }),
                              child: Text(
                                context.tr(_isLogin ? 'register' : 'login'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// "{terms} ve {privacy} metinlerini kabul ediyorum."
  Widget _terms() {
    final link = TextStyle(
      color: context.c.brand,
      fontWeight: FontWeight.w600,
      decoration: TextDecoration.underline,
    );
    final parts = context
        .tr('terms_accept')
        .split(RegExp(r'\{(terms|privacy)\}'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Checkbox(
              value: _accepted,
              isError: _termsMissing,
              onChanged: (v) => setState(() {
                _accepted = v ?? false;
                _termsMissing = false;
              }),
            ),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: parts[0]),
                    TextSpan(
                      text: context.tr('terms_of_service'),
                      style: link,
                      recognizer: _termsTap,
                    ),
                    TextSpan(text: parts[1]),
                    TextSpan(
                      text: context.tr('privacy_policy'),
                      style: link,
                      recognizer: _privacyTap,
                    ),
                    TextSpan(text: parts[2]),
                  ],
                ),
                style: context.t.bodyMedium,
              ),
            ),
          ],
        ),
        if (_termsMissing)
          Padding(
            padding: const EdgeInsets.only(left: Gap.m),
            child: Text(
              context.tr('please_accept_terms'),
              style: context.t.bodySmall!.copyWith(color: context.c.danger),
            ),
          ),
      ],
    );
  }
}
