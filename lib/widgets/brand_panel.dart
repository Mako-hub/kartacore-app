import 'package:flutter/material.dart';
import 'package:mi_despensa_app/l10n/app_strings.dart';
import 'package:mi_despensa_app/widgets/karta_core_mark.dart';

/// La marca sobre verde, en claro y en oscuro.
class BrandPanel extends StatelessWidget {
  static const icon = AssetImage('assets/icons/app_icon_2.png');

  static const _greenLight = Color(0xFF26583F);
  static const _greenDark = Color(0xFF12291F);
  static const _cream = Color(0xFFF6EFE2);
  static const _heroOrange = Color(0xFFE6A04D);

  /// Una franja baja, para ventanas angostas y celulares.
  final bool compact;

  /// Panel alto de la pantalla dividida (web), con todo a la derecha.
  final bool hero;

  const BrandPanel({super.key, this.compact = false, this.hero = false});

  @override
  Widget build(BuildContext context) {
    if (hero) return _buildHero(context);
    final theme = Theme.of(context);
    final soft = _cream.withValues(alpha: 0.78);
    final name = KartaCoreMark(
      onDark: true,
      style: theme.textTheme.titleLarge?.copyWith(
        fontSize: compact ? 20 : 30,
        letterSpacing: compact ? -0.4 : -0.9,
      ),
    );
    final subtitle = Text(
      context.tr('app_subtitle'),
      style: theme.textTheme.bodyMedium?.copyWith(
        fontSize: compact ? 12 : 13,
        height: 1.45,
        color: soft,
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: compact
            ? const LinearGradient(colors: [_greenLight, _greenDark])
            : const RadialGradient(
                center: Alignment(0, -0.35),
                radius: 1.1,
                colors: [_greenLight, _greenDark],
              ),
      ),
      child: compact
          ? Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 20, 10),
              child: Row(
                children: [
                  const _BrandIcon(size: 56),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [name, const SizedBox(height: 2), subtitle],
                    ),
                  ),
                ],
              ),
            )
          : Padding(
              padding: const EdgeInsets.fromLTRB(30, 26, 26, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Expanded(child: Center(child: _BrandIcon(size: 200))),
                  const SizedBox(height: 14),
                  name,
                  const SizedBox(height: 6),
                  // Angosto, para que no quede una palabra sola abajo.
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 245),
                    child: subtitle,
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Icon(Icons.verified_user_outlined, size: 14, color: soft),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          context.tr('secure_footer'),
                          style: TextStyle(fontSize: 11.5, color: soft),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildHero(BuildContext context) {
    final theme = Theme.of(context);
    final lines = context.tr('auth_tagline').split('\n');
    final soft = _cream.withValues(alpha: 0.70);
    final tagline = theme.textTheme.titleLarge?.copyWith(
      fontSize: 34,
      height: 1.16,
      fontWeight: FontWeight.w700,
      letterSpacing: -1,
      color: _cream,
    );
    return ClipRect(
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0.56, -0.72),
            radius: 1.25,
            colors: [Color(0xFF2C6549), Color(0xFF1B4432), Color(0xFF0F251C)],
            stops: [0, 0.48, 1],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const IgnorePointer(
              child: CustomPaint(painter: _BrandRingsPainter()),
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                final tight = constraints.maxWidth < 430;
                final short = constraints.maxHeight < 620;
                final tiny = constraints.maxHeight < 460;
                final iconSize =
                    tiny ? 120.0 : (short ? 150.0 : (tight ? 168.0 : 228.0));
                return Padding(
                  padding: EdgeInsets.fromLTRB(
                    tight ? 36 : 60,
                    tiny ? 20 : (short ? 26 : 40),
                    tight ? 28 : 46,
                    tiny ? 20 : (short ? 26 : 36),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const _BrandIcon(size: 44),
                          const SizedBox(width: 12),
                          KartaCoreMark(
                            onDark: true,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontSize: 21,
                              letterSpacing: -0.5,
                            ),
                          ),
                        ],
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          _HeroIcon(size: iconSize),
                          SizedBox(
                            height: tiny ? 12 : (short ? 22 : 38),
                          ),
                          ConstrainedBox(
                            constraints:
                                BoxConstraints(maxWidth: tight ? 280 : 420),
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(text: lines.first),
                                  if (lines.length > 1)
                                    TextSpan(
                                      text: '\n${lines.sublist(1).join('\n')}',
                                      style:
                                          const TextStyle(color: _heroOrange),
                                    ),
                                ],
                              ),
                              textAlign: TextAlign.right,
                              style: tagline?.copyWith(
                                fontSize:
                                    tiny ? 24 : (short || tight ? 28 : 34),
                                letterSpacing:
                                    tiny ? -0.5 : (tight ? -0.7 : -1),
                              ),
                            ),
                          ),
                          if (!tiny) ...[
                            const SizedBox(height: 14),
                            ConstrainedBox(
                              constraints:
                                  BoxConstraints(maxWidth: tight ? 270 : 360),
                              child: Text(
                                context.tr('app_subtitle'),
                                textAlign: TextAlign.right,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontSize: tight ? 13 : 14,
                                  height: 1.5,
                                  color: soft,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.verified_user_outlined,
                            size: 14,
                            color: _cream.withValues(alpha: 0.66),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              context.tr('secure_footer'),
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: _cream.withValues(alpha: 0.66),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// El ícono con las puntas redondeadas.
class _BrandIcon extends StatelessWidget {
  final double size;

  const _BrandIcon({required this.size});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.18),
        child: Image(image: BrandPanel.icon, width: size, height: size),
      );
}

/// El ícono grande del panel de marca, con sombra.
class _HeroIcon extends StatelessWidget {
  final double size;

  const _HeroIcon({required this.size});

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * 0.175);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: const [
          BoxShadow(
            color: Color(0x7A000000),
            blurRadius: 40,
            offset: Offset(0, 22),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Image(
          image: BrandPanel.icon,
          width: size,
          height: size,
        ),
      ),
    );
  }
}

/// Aros decorativos abajo a la izquierda, lejos del texto.
class _BrandRingsPainter extends CustomPainter {
  const _BrandRingsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(20, size.height - 20);
    const cream = BrandPanel._cream;
    canvas.drawCircle(
      center,
      430,
      Paint()..color = cream.withValues(alpha: 0.018),
    );
    canvas.drawCircle(
      center,
      350,
      Paint()..color = cream.withValues(alpha: 0.010),
    );
    canvas.drawCircle(
      center,
      280,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = cream.withValues(alpha: 0.07),
    );
  }

  @override
  bool shouldRepaint(_BrandRingsPainter oldDelegate) => false;
}
