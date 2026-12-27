import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mi_despensa_app/screens/web/web_sheet.dart';

/// Lo que necesita una columna y si es de las que se achican primero.
typedef ColumnNeed = ({double width, bool shrinks});

/// Reparte el ancho de una planilla: cada columna ocupa lo que necesita y lo
/// que sobra queda libre a la derecha.
class WebColumnFit {
  const WebColumnFit._();

  static const double maxWidth = 420;

  /// Hasta acá se achican las columnas de texto antes de tocar las demás.
  static const double minTextWidth = 96;

  /// Espacio a los lados del texto, la línea de la columna y el redondeo.
  static final double _chrome = WebSheetCell.textPadding.horizontal + 2;
  static const double _sortArrow = 11;

  /// Se miden solo los más largos: medir todos sería lento.
  static const int _measured = 6;

  static double widest(
      BuildContext context, Iterable<String> texts, TextStyle style) {
    final longest = texts.toSet().toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    return longest.take(_measured).fold(0, (width, text) {
      final painter = TextPainter(
        text: TextSpan(
            text: text, style: DefaultTextStyle.of(context).style.merge(style)),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final result = math.max(width, painter.width);
      painter.dispose();
      return result;
    });
  }

  /// Ancho de la columna para [content], sin cortar nunca el título.
  static double column(BuildContext context, String label, double content) {
    final header = label.isEmpty
        ? 0.0
        : widest(context, [label.toUpperCase()],
                WebSheetHeaderLabel.styleOf(context)) +
            _sortArrow;
    return math.min(
        maxWidth, (math.max(header, content) + _chrome).ceilToDouble());
  }

  /// Los anchos finales: nunca suman más que [available].
  static List<double> distribute(List<ColumnNeed> needs, double available) {
    final space = math.max(0.0, available);
    final natural = [for (final need in needs) need.width];
    if (_sum(natural) <= space) return natural;

    final fixed = _sum([
      for (final need in needs)
        if (!need.shrinks) need.width,
    ]);
    final cap = _capFor([
      for (final need in needs)
        if (need.shrinks) need.width,
    ], space - fixed);
    final shrunk = [
      for (final need in needs)
        need.shrinks
            ? math.min(need.width, math.max(cap, minTextWidth))
            : need.width,
    ];
    final total = _sum(shrunk);
    if (total <= space) return shrunk;
    return [for (final width in shrunk) width * space / total];
  }

  /// Tope común con el que [widths] entra en [space]: se achican las anchas y
  /// las angostas quedan como están.
  static double _capFor(List<double> widths, double space) {
    final sorted = [...widths]..sort();
    var left = space;
    for (final (index, width) in sorted.indexed) {
      final share = left / (sorted.length - index);
      if (width > share) return share;
      left -= width;
    }
    return double.infinity;
  }

  static double _sum(Iterable<double> widths) =>
      widths.fold(0, (total, width) => total + width);
}

/// [LayoutBuilder] que vuelve a medir cuando termina de cargar la letra.
class WebFitBuilder extends StatefulWidget {
  final LayoutWidgetBuilder builder;

  const WebFitBuilder({super.key, required this.builder});

  @override
  State<WebFitBuilder> createState() => _WebFitBuilderState();
}

class _WebFitBuilderState extends State<WebFitBuilder> {
  @override
  void initState() {
    super.initState();
    PaintingBinding.instance.systemFonts.addListener(_measureAgain);
  }

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_measureAgain);
    super.dispose();
  }

  void _measureAgain() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
      builder: (context, constraints) => widget.builder(context, constraints));
}
