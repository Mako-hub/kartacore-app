import 'package:flutter/material.dart';

/// La marca «KartaCore» en dos tonos: «Karta» en blanco pálido (o texto oscuro
/// sobre fondos claros) y «Core» en el naranja del logotipo.
class KartaCoreMark extends StatelessWidget {
  static const paleWhite = Color(0xFFF6F1E6);
  static const orange = Color(0xFFD8882A);

  final TextStyle? style;
  final Color? kartaColor;
  final Color coreColor;
  final bool onDark;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  const KartaCoreMark({
    super.key,
    this.style,
    this.kartaColor,
    this.coreColor = orange,
    this.onDark = false,
    this.maxLines,
    this.overflow,
    this.textAlign,
  });

  @override
  Widget build(BuildContext context) {
    final base = DefaultTextStyle.of(context).style.merge(style);
    final isDark = onDark || Theme.of(context).brightness == Brightness.dark;
    final firstColor = kartaColor ??
        (isDark
            ? paleWhite
            : (base.color ?? Theme.of(context).colorScheme.onSurface));

    return Text.rich(
      TextSpan(
        style: base,
        children: [
          TextSpan(
            text: 'Karta',
            style: TextStyle(
              color: firstColor,
              fontWeight: FontWeight.w500,
            ),
          ),
          TextSpan(
            text: 'Core',
            style: TextStyle(
              color: coreColor,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
      maxLines: maxLines,
      overflow: overflow,
      textAlign: textAlign,
    );
  }
}
