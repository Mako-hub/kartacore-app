import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:mi_despensa_app/l10n/app_strings.dart';
import 'package:mi_despensa_app/providers/app_config_provider.dart';
import 'package:mi_despensa_app/services/auth_service.dart';
import 'package:mi_despensa_app/services/invite_link_service.dart';
import 'package:mi_despensa_app/utils/browser_page.dart';
import 'package:mi_despensa_app/utils/session.dart';
import 'package:mi_despensa_app/utils/validators.dart';
import 'package:mi_despensa_app/widgets/auth_layout.dart';
import 'package:provider/provider.dart';

/// Con un enlace de invitación en la dirección abre su página; si no, [child].
class InviteGate extends StatefulWidget {
  final String? link;
  final Widget child;

  const InviteGate({super.key, required this.link, required this.child});

  @override
  State<InviteGate> createState() => _InviteGateState();
}

class _InviteGateState extends State<InviteGate> {
  late String? _link = widget.link;

  @override
  Widget build(BuildContext context) {
    final link = _link;
    if (link == null || link.isEmpty) return widget.child;
    return InviteScreen(
      link: link,
      onDone: () {
        forgetLink();
        setState(() => _link = null);
      },
    );
  }
}

/// Página que abre el botón del correo: la persona elige su contraseña y entra
/// directo al local. El correo ya quedó confirmado al abrir el enlace.
class InviteScreen extends StatefulWidget {
  final String link;
  final VoidCallback onDone;

  const InviteScreen({super.key, required this.link, required this.onDone});

  @override
  State<InviteScreen> createState() => _InviteScreenState();
}

class _InviteScreenState extends State<InviteScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _password = TextEditingController();
  late final _service = InviteLinkService(widget.link);
  InviteLinkInfo? _info;

  /// La cuenta ya está lista: si algo falla después, no se crea otra vez.
  bool _hasAccount = false;
  bool _busy = false;
  String? _error;

  /// Por qué no sirve el enlace: `expired`, `link`, `gone`, `sent`…
  String? _problem;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final info = await _service.info();
      if (!mounted) return;
      setState(() {
        _info = info;
        _hasAccount = info.hasAccount;
        _problem = null;
      });
    } catch (e) {
      debugPrint('Invite link: $e');
      if (!mounted) return;
      setState(() => _problem = e is InviteLinkException ? e.code : 'server');
    }
  }

  /// Corre [action] con el botón ocupado y muestra el error si falla.
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      await action();
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        error = AppStrings.authErrorMessage(
            context.langCodeRead, e.code, e.message);
      }
    } on OtherCompanyException {
      if (mounted) error = context.trRead('invite_other_company');
    } on InviteLinkException catch (e) {
      debugPrint('Invite link: $e');
      if (mounted) {
        error = context.trRead(
            e.code == 'limit' ? 'invite_link_wait' : 'invite_link_server');
      }
    } catch (e) {
      debugPrint('Invite link: $e');
      if (mounted) error = context.trRead('invite_link_server');
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  void _enter(InviteLinkInfo info) {
    if (!_formKey.currentState!.validate()) return;
    _run(() async {
      final auth = context.read<AuthService>();
      final config = context.read<AppConfigProvider>();
      // Igual que en la pantalla de entrada, que quita los espacios.
      final password = _password.text.trim();
      if (!_hasAccount) {
        try {
          await _service.createAccount(_name.text.trim(), password);
        } on InviteLinkException catch (e) {
          // Ya la había creado: por ejemplo, si se cortó la respuesta.
          if (e.code != 'account') rethrow;
        }
        _hasAccount = true;
      }
      final user = await auth.signInWithEmailAndPassword(info.email, password);
      await config.syncAfterAuth(user);
      await _join(info, config);
    });
  }

  /// Acepta la invitación y abre el local.
  Future<void> _join(InviteLinkInfo info, AppConfigProvider config) async {
    await config.refreshAccess();
    final invites = [
      for (final invite in config.pendingInvites)
        if (info.inviteIds.contains(invite.id)) invite,
    ];
    for (final invite in invites) {
      await config.acceptInvite(invite);
    }
    if (!mounted) return;
    if (invites.isEmpty && config.venues.isEmpty) {
      setState(() => _problem = 'gone');
    } else {
      widget.onDone();
    }
  }

  Future<void> _resetPassword(String email) => _run(() async {
        final messenger = ScaffoldMessenger.of(context);
        final notice = context.trRead('reset_email_sent', {'email': email});
        await context.read<AuthService>().sendPasswordResetEmail(email);
        messenger.showSnackBar(SnackBar(content: Text(notice)));
      });

  @override
  Widget build(BuildContext context) {
    final config = context.watch<AppConfigProvider>();
    if (_problem case final problem?) return _buildProblem(context, problem);
    final info = _info;
    // Mientras entra, la sesión cambia: la página queda como está.
    if (info == null || (config.isLoading && !_busy)) {
      return AuthLayout(
        title: context.tr('invite_link_title'),
        subtitle: context.tr('invite_link_loading'),
        children: const [Center(child: CircularProgressIndicator())],
      );
    }
    final current = _busy ? null : config.currentUser?.email?.toLowerCase();
    if (current != null && current != info.email) {
      return _buildOtherAccount(context, info, current);
    }
    final signedIn = current != null && config.isEmailVerified;
    final role = info.role;
    return Form(
      key: _formKey,
      child: AutofillGroup(
        child: AuthLayout(
          title: context.tr('invite_received', {'place': info.place}),
          subtitle: [
            if (role != null)
              context.tr('invite_received_msg',
                  {'role': AppStrings.roleLabel(context.langCode, role)}),
            if (!signedIn)
              context.tr(_hasAccount
                  ? 'invite_link_has_account'
                  : 'invite_link_choose_password'),
          ].join(' '),
          error: _error,
          children: [
            TextFormField(
              key: const ValueKey('email'),
              initialValue: info.email,
              readOnly: true,
              autofillHints: const [AutofillHints.username],
              decoration: InputDecoration(
                labelText: context.tr('email'),
                prefixIcon: const Icon(Icons.alternate_email, size: 20),
              ),
            ),
            const SizedBox(height: 14),
            if (!signedIn) ...[
              if (!_hasAccount) ...[
                TextFormField(
                  key: const ValueKey('name'),
                  controller: _name,
                  autofocus: true,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.name],
                  decoration: InputDecoration(
                    labelText: context.tr('full_name'),
                    prefixIcon: const Icon(Icons.person_outline, size: 20),
                  ),
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? context.trRead('invite_link_name_required')
                      : null,
                ),
                const SizedBox(height: 14),
              ],
              PasswordField(
                key: const ValueKey('password'),
                controller: _password,
                label: context
                    .tr(_hasAccount ? 'password' : 'invite_link_new_password'),
                autofillHints: [
                  _hasAccount
                      ? AutofillHints.password
                      : AutofillHints.newPassword,
                ],
                onSubmitted: () => _enter(info),
                validator: (value) => FormValidators.validatePassword(
                    value?.trim(),
                    lang: context.langCodeRead),
              ),
              if (_hasAccount)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _busy ? null : () => _resetPassword(info.email),
                    child: Text(context.tr('forgot_password')),
                  ),
                ),
              const SizedBox(height: 14),
            ],
            AuthPrimaryButton(
              label: context.tr('invite_link_enter'),
              busy: _busy,
              onPressed: () => signedIn
                  ? _run(() => _join(info, context.read<AppConfigProvider>()))
                  : _enter(info),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOtherAccount(
          BuildContext context, InviteLinkInfo info, String current) =>
      AuthLayout(
        title: context.tr('invite_link_other_title'),
        subtitle: context.tr(
            'invite_link_other_msg', {'email': info.email, 'current': current}),
        error: _error,
        children: [
          AuthPrimaryButton(
            label: context.tr('invite_link_switch'),
            busy: _busy,
            // La dirección conserva el enlace: al recargar vuelve acá.
            onPressed: () => closeSession(context),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            style: authButtonStyle,
            onPressed: widget.onDone,
            child: Text(context.tr('invite_link_stay')),
          ),
        ],
      );

  Widget _buildProblem(BuildContext context, String problem) {
    final expired = problem == 'expired';
    final retry = !const {'expired', 'link', 'gone', 'sent'}.contains(problem);
    return AuthLayout(
      title: context.tr('invite_link_title'),
      subtitle: context.tr(switch (problem) {
        'expired' => 'invite_link_expired',
        'link' => 'invite_link_invalid',
        'gone' => 'invite_link_gone',
        'sent' => 'invite_link_sent',
        _ => 'invite_link_server',
      }),
      error: _error,
      children: [
        if (expired || retry) ...[
          AuthPrimaryButton(
            label: context.tr(expired ? 'invite_link_resend' : 'retry'),
            busy: _busy,
            onPressed: () => _run(() async {
              if (retry) return _load();
              await _service.resend();
              if (mounted) setState(() => _problem = 'sent');
            }),
          ),
          const SizedBox(height: 10),
        ],
        OutlinedButton(
          style: authButtonStyle,
          onPressed: _busy ? null : widget.onDone,
          child: Text(context.tr('invite_link_go_home')),
        ),
      ],
    );
  }
}
