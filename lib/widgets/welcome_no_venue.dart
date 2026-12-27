import 'package:flutter/material.dart';
import 'package:mi_despensa_app/l10n/app_strings.dart';
import 'package:mi_despensa_app/providers/app_config_provider.dart';
import 'package:mi_despensa_app/widgets/account_dialogs.dart';
import 'package:mi_despensa_app/widgets/invite_dialogs.dart';
import 'package:mi_despensa_app/widgets/ui_kit.dart';
import 'package:mi_despensa_app/widgets/venue_dialogs.dart';
import 'package:provider/provider.dart';

/// Lo primero que ve quien todavía no está en ningún local ni empresa.
///
/// Con una invitación esperando no se ofrece crear una empresa: quien la crea
/// ya no puede entrar a la que lo invitó.
class WelcomeNoVenue extends StatefulWidget {
  const WelcomeNoVenue({super.key});

  @override
  State<WelcomeNoVenue> createState() => _WelcomeNoVenueState();
}

class _WelcomeNoVenueState extends State<WelcomeNoVenue> {
  static const _maxWidth = 480.0;

  /// Dijo que lo invitaron, pero no hay ninguna invitación.
  bool _notFound = false;
  bool _busy = false;

  /// Vuelve a leer las invitaciones: pudo llegar una recién. Devuelve si pudo.
  Future<bool> _search() async {
    final messenger = ScaffoldMessenger.of(context);
    final lang = context.langCodeRead;
    setState(() => _busy = true);
    try {
      await context.read<AppConfigProvider>().refreshAccess();
      return true;
    } catch (e) {
      messenger.showSnackBar(SnackBar(
          content: Text(
              AppStrings.translate(lang, 'error_with_detail', {'error': e}))));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _findInvite() async {
    final found = await _search();
    if (found && mounted) setState(() => _notFound = true);
  }

  Future<void> _createCompany() async {
    if (!await _search() || !mounted) return;
    final config = context.read<AppConfigProvider>();
    if (config.canCreateCompany) showCreateCompanyDialog(context, config);
  }

  @override
  Widget build(BuildContext context) {
    final config = context.watch<AppConfigProvider>();
    return Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxWidth),
          child: config.pendingInvites.isNotEmpty
              ? _buildInvites(config)
              : _notFound
                  ? _buildNotFound(config)
                  : _buildChoice(),
        ),
      ),
    );
  }

  Widget _buildInvites(AppConfigProvider config) => EmptyState(
        icon: Icons.mark_email_unread_outlined,
        title: context.tr('welcome_invited_title'),
        message: context.tr('welcome_invited_msg'),
        action: _buttons([
          for (final invite in config.pendingInvites)
            ElevatedButton.icon(
              icon: const Icon(Icons.storefront_outlined, size: 19),
              label:
                  Text(context.tr('invite_received', {'place': invite.place})),
              onPressed: () => showInviteReplyDialog(context, config, invite),
            ),
        ]),
      );

  Widget _buildChoice() => EmptyState(
        icon: Icons.storefront_outlined,
        title: context.tr('welcome_title'),
        message: context.tr('welcome_msg'),
        action: _buttons([
          ElevatedButton.icon(
            icon: const Icon(Icons.mark_email_unread_outlined, size: 19),
            label: Text(context.tr('welcome_invited_btn')),
            onPressed: _busy ? null : _findInvite,
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.apartment_rounded, size: 19),
            label: Text(context.tr('welcome_company_btn')),
            onPressed: _busy ? null : _createCompany,
          ),
        ]),
      );

  Widget _buildNotFound(AppConfigProvider config) => EmptyState(
        icon: Icons.unsubscribe_outlined,
        title: context.tr('welcome_not_found_title'),
        message: context.tr('welcome_not_found_msg',
            {'email': config.currentUser?.email ?? ''}),
        action: _buttons([
          ElevatedButton.icon(
            icon: const Icon(Icons.refresh_rounded, size: 19),
            label: Text(context.tr('welcome_search_btn')),
            onPressed: _busy ? null : _findInvite,
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.logout_rounded, size: 19),
            label: Text(context.tr('welcome_other_email_btn')),
            onPressed: _busy ? null : () => confirmLogout(context),
          ),
          TextButton(
            onPressed: _busy ? null : () => setState(() => _notFound = false),
            child: Text(context.tr('welcome_back_btn')),
          ),
        ]),
      );

  Widget _buttons(List<Widget> buttons) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final button in buttons)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: button),
        ],
      );
}
