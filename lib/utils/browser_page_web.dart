import 'package:web/web.dart' as web;

void reloadPage() => web.window.location.reload();

/// Quita de la dirección lo que vino en el enlace.
void forgetLink() =>
    web.window.history.replaceState(null, '', web.window.location.pathname);

/// Abre un sitio ajeno en otra pestaña, sin darle acceso a esta.
void openLink(String url) =>
    web.window.open(url, '_blank', 'noopener,noreferrer');
