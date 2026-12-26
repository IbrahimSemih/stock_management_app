import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/auth_provider.dart';
import '../../utils/app_theme.dart';
import '../../utils/constants.dart';
import '../../utils/formatters.dart';
import '../../utils/session.dart';
import '../../widgets/password_field.dart';
import '../../widgets/ui.dart';
import '../../widgets/press_button.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  /// Kullanıcı e-postadaki bağlantıya dokunup uygulamaya dönünce durum yenilenir.
  late final _lifecycle = AppLifecycleListener(onResume: _refresh);

  void _refresh() => context.read<AuthProvider>().refreshVerification();

  @override
  void initState() {
    super.initState();
    _lifecycle;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refresh();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _verify(BuildContext context) async {
    final auth = context.read<AuthProvider>();
    final ok = await auth.sendEmailVerification();
    if (!context.mounted) return;
    showMessage(
      context,
      context.tr(
        ok ? 'email_verification_sent' : auth.errorMessage ?? 'error_generic',
      ),
      error: !ok,
    );
  }

  Future<void> _rename(String current) async {
    final name = await promptText(
      context,
      title: context.tr('change_name'),
      label: context.tr('full_name'),
      action: context.tr('save'),
      initial: current,
      keyboardType: TextInputType.name,
      maxLength: 60,
    );
    if (name == null || name == current || !mounted) return;
    final ok = await context.read<AuthProvider>().updateName(name);
    if (!mounted) return;
    showMessage(
      context,
      context.tr(ok ? 'name_changed' : 'name_change_failed'),
      error: !ok,
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final created = user?.metadata.creationTime;
    final name = user?.displayName ??
        user?.email?.split('@').first ??
        context.tr('user');

    return Scaffold(
      appBar: AppBar(title: Text(context.tr('profile'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.xxl),
        children: [
          Text(name, style: context.t.headlineMedium),
          Text(
            user?.email ?? context.tr('not_logged_in'),
            style: context.t.bodyMedium!.copyWith(color: context.c.inkMuted),
          ),
          if (user != null) ...[
            SectionTitle(context.tr('account_info')),
            Panel.rows([
              ActionRow(
                icon: Icons.person_outline,
                title: context.tr('full_name'),
                value: user.displayName,
                onTap: () => _rename(user.displayName ?? ''),
              ),
              ActionRow(
                icon: Icons.mail_outline,
                title: context.tr('email'),
                subtitle: context
                    .tr(user.emailVerified ? 'verified' : 'not_verified'),
                trailing: user.emailVerified
                    ? Icon(Icons.check, color: context.c.stockIn)
                    : TextButton(
                        onPressed: () => _verify(context),
                        child: Text(context.tr('verify')),
                      ),
              ),
              if (created != null)
                ActionRow(
                  icon: Icons.calendar_today_outlined,
                  title: context.tr('member_since'),
                  value: context.fullDate(created),
                ),
            ]),
            SectionTitle(context.tr('security')),
            Panel.rows([
              ActionRow(
                icon: Icons.lock_outline,
                title: context.tr('change_password'),
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => const _PasswordDialog(deleting: false),
                ),
              ),
              ActionRow(
                icon: Icons.delete_outline,
                title: context.tr('delete_account'),
                destructive: true,
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => const _PasswordDialog(deleting: true),
                ),
              ),
            ]),
          ],
        ],
      ),
    );
  }
}

/// Şifre değiştirme ve hesap silme: ikisi de mevcut şifreyi ister.
class _PasswordDialog extends StatefulWidget {
  final bool deleting;
  const _PasswordDialog({required this.deleting});

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _errorKey;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _errorKey = null;
    });
    final auth = context.read<AuthProvider>();
    final ok = widget.deleting
        ? await auth.deleteAccount(_current.text)
        : await auth.changePassword(_current.text, _next.text);
    if (!mounted) return;
    if (!ok) {
      return setState(() {
        _busy = false;
        _errorKey = auth.errorMessage ?? 'error_generic';
      });
    }
    if (widget.deleting) {
      clearAllData(context);
      showMessage(context, context.tr('account_deleted'));
      Navigator.pushNamedAndRemoveUntil(
        context,
        AppConstants.routeLogin,
        (_) => false,
      );
    } else {
      showMessage(context, context.tr('password_changed'));
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final deleting = widget.deleting;
    return AlertDialog(
      scrollable: true,
      title: Text(context.tr(deleting ? 'delete_account' : 'change_password')),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (deleting) ...[
              Text(context.tr('delete_account_confirm')),
              const SizedBox(height: Gap.l),
            ],
            PasswordField(
              controller: _current,
              label: context.tr('current_password'),
              validator: (v) => v == null || v.isEmpty
                  ? context.tr('please_enter_password')
                  : null,
            ),
            if (!deleting) ...[
              const SizedBox(height: Gap.l),
              PasswordField(
                controller: _next,
                label: context.tr('new_password'),
                isNew: true,
                validator: (v) => (v?.length ?? 0) < 6
                    ? context.tr('invalid_password')
                    : null,
              ),
              const SizedBox(height: Gap.l),
              PasswordField(
                controller: _confirm,
                label: context.tr('confirm_password'),
                isNew: true,
                validator: (v) => v == _next.text
                    ? null
                    : context.tr('passwords_do_not_match'),
              ),
            ],
            if (_errorKey != null) ...[
              const SizedBox(height: Gap.m),
              Text(
                context.tr(_errorKey!),
                style: context.t.bodyMedium!.copyWith(color: context.c.danger),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text(context.tr('cancel')),
        ),
        PressButton(
          tone: deleting ? PressTone.danger : PressTone.primary,
          phase: _busy ? PressPhase.busy : PressPhase.idle,
          onPressed: _submit,
          label: context.tr(deleting ? 'delete' : 'update'),
        ),
      ],
    );
  }
}
