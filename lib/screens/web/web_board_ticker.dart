import 'package:flutter/material.dart';
import 'package:mi_despensa_app/screens/web/web_board.dart' show boardSpan;
import 'package:mi_despensa_app/utils/board.dart';
import 'package:mi_despensa_app/utils/reduced_motion.dart';

/// Los renglones del pizarrón pasando de derecha a izquierda. Lo nuevo entra en
/// la vuelta siguiente, para que nada salte mientras se lee.
class WebBoardTicker extends StatefulWidget {
  final List<BoardLine> lines;
  final bool paused;
  final ValueChanged<BoardLine> onOpen;

  const WebBoardTicker({
    super.key,
    required this.lines,
    required this.paused,
    required this.onOpen,
  });

  @override
  State<WebBoardTicker> createState() => _WebBoardTickerState();
}

class _WebBoardTickerState extends State<WebBoardTicker>
    with SingleTickerProviderStateMixin {
  static const _pixelsPerSecond = 60;
  static const _gap = 34.0;

  late final AnimationController _lap;

  /// Una vuelta entera: se dibuja dos veces seguidas para que no haya corte.
  final _lapKey = GlobalKey();
  late List<BoardLine> _shown = widget.lines;
  bool _hover = false;

  @override
  void initState() {
    super.initState();
    _lap = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 20),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) _startLap();
      });
    WidgetsBinding.instance.addPostFrameCallback((_) => _startLap());
  }

  @override
  void didUpdateWidget(WebBoardTicker old) {
    super.didUpdateWidget(old);
    if (old.paused != widget.paused) _applyPause();
  }

  @override
  void dispose() {
    _lap.dispose();
    super.dispose();
  }

  void _startLap() {
    if (!mounted) return;
    setState(() => _shown = widget.lines);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final width = _lapKey.currentContext?.size?.width;
      if (!mounted || width == null) return;
      _lap
        ..duration =
            Duration(milliseconds: (width / _pixelsPerSecond * 1000).round())
        ..value = 0;
      _applyPause();
    });
  }

  void _applyPause() {
    if (widget.paused || _hover) {
      _lap.stop();
    } else {
      _lap.forward();
    }
  }

  void _setHover(bool on) {
    _hover = on;
    _applyPause();
  }

  @override
  Widget build(BuildContext context) {
    if (prefersReducedMotion(context)) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: _buildLap(context, widget.lines),
      );
    }
    return MouseRegion(
      onEnter: (_) => _setHover(true),
      onExit: (_) => _setHover(false),
      child: LayoutBuilder(
        builder: (context, constraints) => ClipRect(
          child: OverflowBox(
            alignment: Alignment.centerLeft,
            minWidth: 0,
            maxWidth: double.infinity,
            child: AnimatedBuilder(
              animation: _lap,
              builder: (context, child) => FractionalTranslation(
                translation: Offset(-_lap.value / 2, 0),
                child: child,
              ),
              child: RepaintBoundary(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Con poco texto, una vuelta mide al menos lo que se ve.
                    ConstrainedBox(
                      key: _lapKey,
                      constraints:
                          BoxConstraints(minWidth: constraints.maxWidth),
                      child: _buildLap(context, _shown),
                    ),
                    ExcludeSemantics(
                      child: ConstrainedBox(
                        constraints:
                            BoxConstraints(minWidth: constraints.maxWidth),
                        child: _buildLap(context, _shown),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLap(BuildContext context, List<BoardLine> lines) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(right: _gap),
              child: MouseRegion(
                cursor:
                    line.opens ? SystemMouseCursors.click : MouseCursor.defer,
                child: GestureDetector(
                  onTap: line.opens ? () => widget.onOpen(line) : null,
                  child: Text.rich(
                    boardSpan(context, line),
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
            ),
        ],
      );
}
