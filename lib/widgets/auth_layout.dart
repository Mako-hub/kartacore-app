import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mi_despensa_app/l10n/app_strings.dart';
import 'package:mi_despensa_app/theme/web_theme.dart';
import 'package:mi_despensa_app/widgets/brand_panel.dart';
import 'package:mi_despensa_app/widgets/cloche_reveal.dart';
import 'package:mi_despensa_app/widgets/karta_core_mark.dart';
import 'package:mi_despensa_app/widgets/language_menu.dart';

/// Botones a todo el ancho de las pantallas de acceso.
const authButtonStyle = ButtonStyle(
  minimumSize: WidgetStatePropertyAll(Size.fromHeight(42)),
  visualDensity: VisualDensity.standard,
);

/// Tarjeta de las pantallas de acceso: la marca a un lado, el contenido al
/// otro y el idioma arriba. En la web va siempre en oscuro, tenga el tema que
/// tenga la consola.
class AuthLayout extends StatelessWidget {
  /// Desde este ancho la marca va al costado del contenido.
  static const _wideMinWidth = 780.0;

  /// Desde este ancho la web usa la pantalla dividida a toda altura.
  static const splitMinWidth = 900.0;

  static final _darkTheme = WebThemeData.dark();
  static final _splitTheme = _buildSplitTheme();

  static ThemeData _buildSplitTheme() {
    OutlineInputBorder line(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: BorderSide(color: color, width: width),
        );
    final base = _darkTheme;
    final error = base.colorScheme.error;
    return base.copyWith(
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        fillColor: const Color(0xFF13110B),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 18.5),
        hintStyle: const TextStyle(fontSize: 14, color: Color(0xFF756B57)),
        prefixIconColor: const Color(0xFF9C8F73),
        suffixIconColor: const Color(0xFF9C8F73),
        border: line(const Color(0xFF2E2819)),
        enabledBorder: line(const Color(0xFF2E2819)),
        focusedBorder: line(KartaCoreMark.orange, 1.2),
        errorBorder: line(error),
        focusedErrorBorder: line(error, 1.2),
      ),
    );
  }

  final String title;
  final String subtitle;

  /// Aviso de error arriba del contenido.
  final String? error;
  final List<Widget> children;

  /// Contenido propio de la pantalla dividida. Sin esto, la pantalla usa la
  /// tarjeta de siempre.
  final List<Widget>? splitChildren;

  /// Si la tarjeta entra tapada por una campana que se levanta.
  final bool entrance;
  final bool dark;

  const AuthLayout({
    super.key,
    required this.title,
    required this.subtitle,
    this.error,
    required this.children,
    this.splitChildren,
    this.entrance = false,
    this.dark = kIsWeb,
  });

  @override
  Widget build(BuildContext context) {
    if (!dark) return _buildPage();
    final background = ColorTween(
      begin: entrance ? Theme.of(context).scaffoldBackgroundColor : null,
      end: _darkTheme.scaffoldBackgroundColor,
    );
    return Theme(
      data: _darkTheme,
      // Con la consola en claro, el fondo no se corta de golpe.
      child: TweenAnimationBuilder<Color?>(
        tween: background,
        duration: const Duration(milliseconds: 250),
        child: _buildPage(),
        builder: (context, color, page) => ColoredBox(
          color: color ?? _darkTheme.scaffoldBackgroundColor,
          child: page,
        ),
      ),
    );
  }

  Widget _buildPage() => Scaffold(
        backgroundColor: dark ? Colors.transparent : null,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= _wideMinWidth;
              if (dark &&
                  splitChildren != null &&
                  constraints.maxWidth >= splitMinWidth) {
                return _buildSplit(context, constraints);
              }
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  // El idioma se desliza con la tarjeta: nunca la tapa.
                  child: Stack(
                    fit: StackFit.passthrough,
                    children: [
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 60,
                          ),
                          child: ConstrainedBox(
                            constraints:
                                BoxConstraints(maxWidth: wide ? 860 : 430),
                            child: ClocheReveal(
                              enabled: entrance && wide,
                              viewHeight: constraints.maxHeight,
                              child: _buildCard(context, wide: wide),
                            ),
                          ),
                        ),
                      ),
                      const Positioned(
                        top: 12,
                        right: 14,
                        child: LanguageMenu(),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      );

  Widget _buildSplit(BuildContext context, BoxConstraints constraints) {
    final leftWidth = constraints.maxWidth * 0.47;
    final tightForm = constraints.maxWidth * 0.53 < 560;
    return Theme(
      data: _splitTheme,
      child: Builder(
        builder: (context) {
          final panel = ColoredBox(
            color: WebColors.bg(dark: true),
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0.56, 0.04),
                  radius: 0.95,
                  colors: [Color(0x14D8882A), Colors.transparent],
                  stops: [0, 0.7],
                ),
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.symmetric(
                        horizontal: tightForm ? 28 : 48,
                        vertical: 60,
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: (constraints.maxHeight - 120)
                              .clamp(0.0, 100000.0)
                              .toDouble(),
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 388),
                            child: _buildContent(context, split: true),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const Positioned(
                    top: 22,
                    right: 26,
                    child: LanguageMenu(subtle: true),
                  ),
                ],
              ),
            ),
          );
          return SizedBox(
            height: constraints.maxHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: leftWidth,
                  child: const BrandPanel(hero: true),
                ),
                Expanded(
                  child: AuthLayoutScope(
                    split: true,
                    child: ClocheReveal(
                      enabled: entrance,
                      viewHeight: constraints.maxHeight,
                      child: panel,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildCard(BuildContext context, {required bool wide}) {
    final content = Padding(
      padding: wide
          ? const EdgeInsets.fromLTRB(40, 34, 40, 34)
          : const EdgeInsets.fromLTRB(22, 22, 22, 24),
      child: _buildContent(context),
    );
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: wide
          ? IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(width: 370, child: BrandPanel()),
                  Expanded(child: content),
                ],
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [const BrandPanel(compact: true), content],
            ),
    );
  }

  Widget _buildContent(BuildContext context, {bool split = false}) {
    final theme = Theme.of(context);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: theme.textTheme.titleLarge?.copyWith(
            fontSize: split ? 31 : 22,
            letterSpacing: split ? -0.8 : -0.5,
            height: split ? 1.12 : null,
          ),
        ),
        SizedBox(height: split ? 9 : 4),
        Text(
          subtitle,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontSize: split ? 14 : 13,
            color: theme.colorScheme.onSurface
                .withValues(alpha: split ? 0.62 : 0.65),
          ),
        ),
        SizedBox(height: split ? 32 : 22),
        if (error case final error?) ...[
          _ErrorBox(error),
          const SizedBox(height: 16),
        ],
        ...(split ? (splitChildren ?? children) : children),
      ],
    );
  }
}

/// Marca si la pantalla de acceso está en modo dividido (web ancha).
class AuthLayoutScope extends InheritedWidget {
  final bool split;

  const AuthLayoutScope({
    super.key,
    required this.split,
    required super.child,
  });

  static bool splitOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AuthLayoutScope>()?.split ??
      false;

  @override
  bool updateShouldNotify(AuthLayoutScope oldWidget) =>
      split != oldWidget.split;
}

/// Contraseña con el botón para verla.
class PasswordField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final String? Function(String? value) validator;
  final Iterable<String> autofillHints;

  /// Sin etiqueta ni ícono adentro: la etiqueta va arriba, en la pantalla
  /// dividida.
  final bool outsideLabel;

  /// Texto de ayuda dentro del campo vacío (solo en la pantalla dividida).
  final String? hintText;

  /// Al apretar Enter; sin esto, pasa al campo siguiente.
  final VoidCallback? onSubmitted;

  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.icon = Icons.lock_outline,
    required this.validator,
    this.autofillHints = const [AutofillHints.password],
    this.outsideLabel = false,
    this.hintText,
    this.onSubmitted,
  });

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: widget.controller,
        decoration: InputDecoration(
          labelText: widget.outsideLabel ? null : widget.label,
          hintText: widget.outsideLabel ? widget.hintText : null,
          prefixIcon: widget.outsideLabel ? null : Icon(widget.icon, size: 20),
          suffixIcon: IconButton(
            icon: Icon(
              _obscure
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              size: 20,
            ),
            onPressed: () => setState(() => _obscure = !_obscure),
          ),
        ),
        obscureText: _obscure,
        autofillHints: widget.autofillHints,
        textInputAction: widget.onSubmitted == null
            ? TextInputAction.next
            : TextInputAction.done,
        onFieldSubmitted: switch (widget.onSubmitted) {
          final submit? => (_) => submit(),
          null => null,
        },
        validator: widget.validator,
      );
}

/// Botón principal; mientras [busy], muestra que está trabajando.
class AuthPrimaryButton extends StatelessWidget {
  final String label;
  final bool busy;
  final VoidCallback onPressed;

  const AuthPrimaryButton({
    super.key,
    required this.label,
    required this.busy,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final split = AuthLayoutScope.splitOf(context);
    final child = busy
        ? SizedBox(
            height: 20,
            width: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: split ? const Color(0xFF16281F) : null,
            ),
          )
        : Text(label);
    if (!split) {
      return ElevatedButton(
        style: authButtonStyle,
        onPressed: busy ? null : onPressed,
        child: child,
      );
    }
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: KartaCoreMark.paleWhite,
        foregroundColor: const Color(0xFF16281F),
        disabledBackgroundColor: const Color(0xFF2E2819),
        disabledForegroundColor: const Color(0xFF9C8F73),
        elevation: 0,
        minimumSize: const Size.fromHeight(50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
        textStyle: const TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.1,
        ),
      ),
      onPressed: busy ? null : onPressed,
      child: child,
    );
  }
}

/// La línea con "o" entre el botón principal y el otro camino.
class AuthSeparator extends StatelessWidget {
  const AuthSeparator({super.key});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    final line = Expanded(
      child: Divider(color: color.withValues(alpha: 0.12)),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          line,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              context.tr('or_separator'),
              style: TextStyle(
                fontSize: 12,
                color: color.withValues(alpha: 0.65),
              ),
            ),
          ),
          line,
        ],
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  final String message;

  const _ErrorBox(this.message);

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.error;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: TextStyle(color: color, fontSize: 13)),
          ),
        ],
      ),
    );
  }
}
