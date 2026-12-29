import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mi_despensa_app/l10n/app_strings.dart';
import 'package:mi_despensa_app/models/data_models.dart';
import 'package:mi_despensa_app/providers/app_config_provider.dart';
import 'package:mi_despensa_app/providers/inventory_management_provider.dart';
import 'package:mi_despensa_app/screens/web/web_board_ticker.dart';
import 'package:mi_despensa_app/screens/web/web_ui.dart';
import 'package:mi_despensa_app/services/firestore_service.dart';
import 'package:mi_despensa_app/services/news_service.dart';
import 'package:mi_despensa_app/theme/web_theme.dart';
import 'package:mi_despensa_app/utils/board.dart';
import 'package:mi_despensa_app/utils/reduced_motion.dart';
import 'package:provider/provider.dart';

/// El pizarrón de la cocina: una franja con lo urgente fijo y el resto pasando,
/// que se abre para verlo todo. Sin nada que decir no ocupa lugar.
///
/// Va con una key por local: al cambiar de local empieza de cero.
class WebBoard extends StatefulWidget {
  final String restaurantId;
  final ValueChanged<BoardLine> onOpen;
  final VoidCallback onHide;
  final Future<List<BoardLine>?> Function(String languageCode) loadNews;
  final DateTime Function() now;

  const WebBoard({
    super.key,
    required this.restaurantId,
    required this.onOpen,
    required this.onHide,
    this.loadNews = fetchNews,
    this.now = DateTime.now,
  });

  @override
  State<WebBoard> createState() => _WebBoardState();
}

class _WebBoardState extends State<WebBoard> {
  static const _height = 32.0;
  static const _newsEvery = Duration(minutes: 30);

  /// El servidor contesta con lo que tiene y busca después: la primera vez
  /// puede no tener nada.
  static const _newsRetry = Duration(minutes: 1);

  StreamSubscription<List<ActivityLogEntry>>? _logsSubscription;
  Timer? _newsTimer;
  Timer? _retryTimer;
  List<ActivityLogEntry> _logs = const [];
  List<BoardLine> _news = const [];
  String? _newsLang;
  bool _open = false;
  bool _paused = false;

  @override
  void initState() {
    super.initState();
    final now = widget.now();
    _logsSubscription = context
        .read<FirestoreService>()
        .watchActivity(
          widget.restaurantId,
          since: DateTime(now.year, now.month, now.day),
          limit: Board.maxLogs,
        )
        .listen(
          (logs) => setState(() => _logs = logs),
          onError: (Object e) => debugPrint('Failed to watch activity: $e'),
        );
    // También pone al día "vence mañana" si la consola queda abierta de noche.
    _newsTimer = Timer.periodic(_newsEvery, (_) => _loadNews());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lang = context.langCode;
    if (lang == _newsLang) return;
    _newsLang = lang;
    _news = const [];
    _retryTimer?.cancel();
    unawaited(_loadNews(retry: true));
  }

  @override
  void dispose() {
    _logsSubscription?.cancel();
    _newsTimer?.cancel();
    _retryTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadNews({bool retry = false}) async {
    final lang = _newsLang!;
    final news = await widget.loadNews(lang);
    // Pudo cambiar el idioma mientras llegaban.
    if (!mounted || lang != _newsLang) return;
    setState(() => _news = news ?? _news);
    if (retry && _news.isEmpty) _retryTimer = Timer(_newsRetry, _loadNews);
  }

  /// Nombres que ya están en lo que se lee del local, por id de usuario.
  Map<String, String> _names(
          InventoryManagementProvider inventory, AppUser? me) =>
      {
        for (final transfer in inventory.transfers) ...{
          transfer.sentBy: transfer.sentByName,
          if (transfer.closedBy case final id?) id: transfer.closedByName ?? '',
        },
        for (final request in inventory.requests)
          request.requestedBy: request.requestedByName,
        for (final order in inventory.orders)
          order.createdBy: order.createdByName,
        if (me != null) me.uid: me.name ?? '',
      };

  @override
  Widget build(BuildContext context) {
    final inventory = context.watch<InventoryManagementProvider>();
    final config = context.watch<AppConfigProvider>();
    final board = Board.of(
      venueId: widget.restaurantId,
      lang: context.langCode,
      now: widget.now(),
      items: inventory.inventoryItems,
      transfers: inventory.transfers,
      // Los responde un gerente: al resto no le sirve el aviso.
      requests: config.canManageRestaurant(widget.restaurantId)
          ? inventory.incomingRequests
          : const [],
      orders: inventory.orders,
      logs: _logs,
      names: _names(inventory, config.currentUser),
    );
    if (board.isEmpty && _news.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildStrip(context, board, constraints.maxWidth),
          if (_open)
            _BoardPanel(
              board: board,
              news: _news,
              wide: constraints.maxWidth >= 900,
              onOpen: widget.onOpen,
            ),
        ],
      ),
    );
  }

  Widget _buildStrip(BuildContext context, Board board, double width) {
    final moving = [...board.todo, ..._mixed(board.diary, _news)];
    final chips = _chips(
        board.urgent,
        switch (width) {
          >= 1200 => 3,
          >= 900 => 2,
          _ => 1,
        });
    final chipWidth = width >= 900 ? 220.0 : 130.0;
    final hidden = board.urgent.length - chips.length;
    return Container(
      height: _height,
      decoration: BoxDecoration(
        color: WebPalette.surface2(context),
        border: Border(bottom: BorderSide(color: WebPalette.border(context))),
      ),
      child: Row(
        children: [
          _buildToggle(context),
          for (final line in chips)
            _BoardChip(
              line: line,
              maxWidth: chipWidth,
              onPressed: () => widget.onOpen(line),
            ),
          if (hidden > 0)
            _BoardChip(
              line: BoardLine(context.tr('board_more', {'count': hidden})),
              maxWidth: chipWidth,
              onPressed: () => setState(() => _open = true),
            ),
          const SizedBox(width: 6),
          Expanded(
            child: moving.isEmpty
                ? const SizedBox.shrink()
                : WebBoardTicker(
                    // Los textos cambian de idioma en el acto.
                    key: ValueKey(context.langCode),
                    lines: moving,
                    paused: _paused,
                    onOpen: widget.onOpen,
                  ),
          ),
          if (moving.isNotEmpty && !prefersReducedMotion(context))
            WebIconButton(
              icon: _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
              tooltip: context.tr(_paused ? 'board_resume' : 'board_pause'),
              onPressed: () => setState(() => _paused = !_paused),
            ),
          WebIconButton(
            icon: Icons.close_rounded,
            tooltip: context.tr('board_hide'),
            onPressed: widget.onHide,
          ),
          const SizedBox(width: 6),
        ],
      ),
    );
  }

  Widget _buildToggle(BuildContext context) {
    void toggle() => setState(() => _open = !_open);
    return WebFocusable(
      onPressed: toggle,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: toggle,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  size: 16,
                  color: WebPalette.primaryInk(context),
                ),
                const SizedBox(width: 4),
                Text(
                  context.tr('board_title'),
                  style: webSans(
                    context,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: WebPalette.primaryInk(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Lo primero de lo urgente y, si no entra todo, el último renglón: ahí están
  /// los agotados o lo que faltó, que si no quedarían tapados por lo que vence.
  static List<BoardLine> _chips(List<BoardLine> urgent, int max) =>
      urgent.length <= max || max < 2
          ? urgent.take(max).toList()
          : [...urgent.take(max - 1), urgent.last];

  /// Uno del diario, una noticia, y así.
  static List<BoardLine> _mixed(List<BoardLine> a, List<BoardLine> b) => [
        for (var i = 0; i < a.length || i < b.length; i++) ...[
          if (i < a.length) a[i],
          if (i < b.length) b[i],
        ],
      ];
}

/// Texto de un renglón: hora, quién y qué.
TextSpan boardSpan(
  BuildContext context,
  BoardLine line, {
  bool detailed = false,
}) =>
    TextSpan(
      style: webSans(
        context,
        fontSize: 12,
        color: switch (line.tone) {
          BoardTone.danger => WebPalette.danger(context),
          BoardTone.warning => WebPalette.warning(context),
          _ => WebPalette.ink2(context),
        },
      ),
      children: [
        if (line.time case final time?)
          TextSpan(
            text: '${DateFormat.Hm().format(time)}  ',
            style: webMono(context,
                fontSize: 11, color: WebPalette.muted(context)),
          ),
        if (line.who case final who?)
          TextSpan(
            text: '$who ',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: line.tone == BoardTone.news
                  ? WebPalette.info(context)
                  : WebPalette.primaryInk(context),
            ),
          ),
        TextSpan(text: line.text),
        if (detailed && line.detail != null) TextSpan(text: ': ${line.detail}'),
      ],
    );

class _BoardChip extends StatelessWidget {
  final BoardLine line;
  final double maxWidth;
  final VoidCallback onPressed;

  const _BoardChip({
    required this.line,
    required this.maxWidth,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: WebFocusable(
          onPressed: onPressed,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: onPressed,
              child: Container(
                constraints: BoxConstraints(maxWidth: maxWidth),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: switch (line.tone) {
                    BoardTone.danger => WebPalette.dangerSoft(context),
                    BoardTone.warning => WebPalette.warningSoft(context),
                    _ => WebPalette.surface3(context),
                  },
                  borderRadius: BorderRadius.circular(WebColors.radiusSm),
                ),
                child: Tooltip(
                  message: line.text,
                  child: Text.rich(
                    boardSpan(context, line),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Las cuatro columnas del pizarrón abierto.
class _BoardPanel extends StatelessWidget {
  static const _maxHeight = 260.0;
  static const _maxLines = 8;

  final Board board;
  final List<BoardLine> news;
  final bool wide;
  final ValueChanged<BoardLine> onOpen;

  const _BoardPanel({
    required this.board,
    required this.news,
    required this.wide,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final columns = [
      _buildColumn(context, 'board_urgent', board.urgent),
      _buildColumn(context, 'board_todo', board.todo),
      _buildColumn(context, 'board_diary', board.diary),
      _buildColumn(context, 'board_news', news),
    ];
    return Container(
      constraints: const BoxConstraints(maxHeight: _maxHeight),
      width: double.infinity,
      decoration: BoxDecoration(
        color: WebPalette.surface(context),
        border: Border(bottom: BorderSide(color: WebPalette.border(context))),
      ),
      child: SingleChildScrollView(
        child: wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final column in columns) Expanded(child: column),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: columns,
              ),
      ),
    );
  }

  Widget _buildColumn(
      BuildContext context, String title, List<BoardLine> lines) {
    final muted =
        webSans(context, fontSize: 12, color: WebPalette.muted(context));
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.tr(title).toUpperCase(),
            style: webMono(
              context,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: WebPalette.muted(context),
            ),
          ),
          const SizedBox(height: 6),
          if (lines.isEmpty) Text(context.tr('board_nothing'), style: muted),
          for (final line in lines.take(_maxLines))
            _BoardRow(line: line, onOpen: onOpen),
          if (lines.length > _maxLines)
            Text(
              context.tr('board_more', {'count': lines.length - _maxLines}),
              style: muted,
            ),
        ],
      ),
    );
  }
}

class _BoardRow extends StatelessWidget {
  final BoardLine line;
  final ValueChanged<BoardLine> onOpen;

  const _BoardRow({required this.line, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final text = Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Text.rich(
        boardSpan(context, line, detailed: true),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
    if (!line.opens) return text;
    return WebFocusable(
      onPressed: () => onOpen(line),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onOpen(line),
          child: text,
        ),
      ),
    );
  }
}
