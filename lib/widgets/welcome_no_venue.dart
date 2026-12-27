import 'package:flutter/material.dart';
import 'package:mi_despensa_app/l10n/app_strings.dart';
import 'package:mi_despensa_app/providers/app_config_provider.dart';
import 'package:mi_despensa_app/widgets/invite_dialogs.dart';
import 'package:mi_despensa_app/widgets/ui_kit.dart';
import 'package:mi_despensa_app/widgets/venue_dialogs.dart';
import 'package:provider/provider.dart';

/// Lo primero que ve quien todavía no está en ningún local ni empresa.
///
/// Con una invitación esperando no se ofrece crear una empresa: quien la crea
/// ya no puede entrar a la que lo invitó. Sin invitación abre directamente la
/// ventana para crear su empresa.
class WelcomeNoVenue extends StatefulWidget {
  const WelcomeNoVenue({super.key});

  @override
  State<WelcomeNoVenue> createState() => _WelcomeNoVenueState();
}

class _WelcomeNoVenueState extends State<WelcomeNoVenue> {
  static const _maxWidth = 480.0;

  bool _busy = false;
  bool _autoOpened = false;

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

  Future<void> _createCompany() async {
    if (!await _search() || !mounted) return;
    final config = context.read<AppConfigProvider>();
    if (config.canCreateCompany) showCreateCompanyDialog(context, config);
  }

  @override
  Widget build(BuildContext context) {
    final config = context.watch<AppConfigProvider>();
    final hasInvites = config.pendingInvites.isNotEmpty;
    if (!hasInvites && !_autoOpened) {
      _autoOpened = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final current = context.read<AppConfigProvider>();
        if (current.canCreateCompany) {
          showCreateCompanyDialog(context, current);
        }
      });
    }
    return Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxWidth),
          child: hasInvites ? _buildInvites(config) : _buildCreateCompany(),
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

  Widget _buildCreateCompany() => EmptyState(
        icon: Icons.apartment_rounded,
        title: context.tr('welcome_title'),
        message: context.tr('welcome_msg'),
        action: _buttons([
          ElevatedButton.icon(
            icon: const Icon(Icons.apartment_rounded, size: 19),
            label: Text(context.tr('welcome_company_btn')),
            onPressed: _busy ? null : _createCompany,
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
