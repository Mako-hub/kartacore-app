import 'package:mi_despensa_app/l10n/app_strings.dart';
import 'package:mi_despensa_app/models/data_models.dart';
import 'package:mi_despensa_app/models/stock_request.dart';
import 'package:mi_despensa_app/models/stock_transfer.dart';
import 'package:mi_despensa_app/models/supplier_order.dart';
import 'package:mi_despensa_app/utils/inventory_query.dart';

enum BoardTone { danger, warning, normal, news }

/// Un renglón del pizarrón y lo que abre al tocarlo.
class BoardLine {
  final BoardTone tone;

  /// Quién lo hizo, o de qué medio es la noticia. Va resaltado.
  final String? who;
  final String text;

  /// Lo que se agrega con el pizarrón abierto, donde hay más lugar.
  final String? detail;

  /// Hora del movimiento.
  final DateTime? time;

  /// Producto que abre en Inventario, o con qué filtro se abre.
  final InventoryItem? item;
  final InventoryQuery? query;

  /// Sección de la consola que abre, por la clave de su nombre.
  final String? section;
  final String? url;

  const BoardLine(
    this.text, {
    this.tone = BoardTone.normal,
    this.who,
    this.detail,
    this.time,
    this.item,
    this.query,
    this.section,
    this.url,
  });

  bool get opens =>
      item != null || query != null || section != null || url != null;
}

/// Lo que dice el pizarrón. Nunca lleva precios: lo ve todo el equipo.
class Board {
  /// Movimientos que se leen del día, los últimos.
  static const maxLogs = 100;

  final List<BoardLine> urgent;
  final List<BoardLine> todo;
  final List<BoardLine> diary;

  const Board({
    this.urgent = const [],
    this.todo = const [],
    this.diary = const [],
  });

  bool get isEmpty => urgent.isEmpty && todo.isEmpty && diary.isEmpty;

  /// [names] son los nombres por id de usuario: el historial guarda solo el
  /// correo. [requests] son los pedidos que esperan respuesta de este local.
  factory Board.of({
    required String venueId,
    required String lang,
    required DateTime now,
    List<InventoryItem> items = const [],
    List<StockTransfer> transfers = const [],
    List<StockRequest> requests = const [],
    List<SupplierOrder> orders = const [],
    List<ActivityLogEntry> logs = const [],
    Map<String, String> names = const {},
  }) {
    final words = _Words(lang);
    return Board(
      urgent: [
        ..._expiring(items, words, now),
        ..._out(items, words),
        for (final transfer in transfers)
          if (transfer.fromVenueId == venueId &&
              transfer.missing > 0 &&
              _isToday(transfer.closedAt?.toDate(), now))
            BoardLine(
              words.t('board_missing', {
                'venue': transfer.toVenueName,
                'what': words.amount(
                    transfer.productName, transfer.missing, transfer.unit),
              }),
              tone: BoardTone.danger,
              section: 'operations',
            ),
      ],
      todo: [
        for (final transfer in transfers)
          if (transfer.isPending && transfer.toVenueId == venueId)
            BoardLine(
              words
                  .t(transfer.isReturn ? 'board_returning' : 'board_incoming', {
                'venue': transfer.fromVenueName,
                'what': words.amount(
                    transfer.productName, transfer.quantity, transfer.unit),
              }),
              section: 'operations',
            ),
        for (final request in requests)
          BoardLine(
            words.t('board_request', {
              'venue': request.toVenueName,
              'what': words.amount(
                  request.productName, request.quantity, request.unit),
            }),
            section: 'operations',
          ),
        for (final order in orders)
          if (order.isOpen && (order.daysToArrive(now) ?? 1) <= 0)
            BoardLine(
              words.t(
                  order.isLate(now) ? 'board_order_late' : 'board_order_today',
                  {
                    'supplier': order.supplierName.isEmpty
                        ? '#${order.number}'
                        : order.supplierName,
                  }),
              tone: order.isLate(now) ? BoardTone.warning : BoardTone.normal,
              section: 'nav_purchases',
            ),
        for (final item in items)
          if (item.equipmentStatus == EquipmentStatus.maintenance)
            BoardLine(words.t('board_repair', {'product': item.productName}),
                item: item),
      ],
      diary: _diary(logs, items, names, words, now),
    );
  }

  static bool _isToday(DateTime? date, DateTime now) =>
      date != null &&
      date.year == now.year &&
      date.month == now.month &&
      date.day == now.day;

  /// Lo vencido y lo que vence pronto, primero lo más atrasado.
  static List<BoardLine> _expiring(
      List<InventoryItem> items, _Words words, DateTime now) {
    final dated = [
      for (final item in items)
        if (item.quantity > 0)
          if (daysToExpiry(item, now) case final days?
              when days <= InventoryQuery.expiringDays)
            (item, days),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    return [
      for (final (item, days) in dated)
        BoardLine(
          switch (days) {
            < 0 => words
                .plural('board_expired', -days, {'product': item.productName}),
            0 => words.t('board_expires_today', {'product': item.productName}),
            _ => words.plural(
                'board_expires_in', days, {'product': item.productName}),
          },
          tone: days < 0 ? BoardTone.danger : BoardTone.warning,
          item: item,
        ),
    ];
  }

  /// Todos los agotados en un renglón.
  static List<BoardLine> _out(List<InventoryItem> items, _Words words) {
    final out = [
      for (final item in items)
        if (item.quantity <= 0 || item.isOutOfService86) item,
    ];
    return [
      if (out.isNotEmpty)
        BoardLine(
          words.plural(
              'board_out', out.length, {'product': out.first.productName}),
          detail: out.length == 1
              ? null
              : out.map((item) => item.productName).join(', '),
          tone: BoardTone.danger,
          item: out.length == 1 ? out.single : null,
          query: const InventoryQuery(stock: StockFilter.out),
        ),
    ];
  }

  /// Los movimientos de hoy: lo que una persona hizo varias veces va junto.
  static List<BoardLine> _diary(
    List<ActivityLogEntry> logs,
    List<InventoryItem> items,
    Map<String, String> names,
    _Words words,
    DateTime now,
  ) {
    final groups = <(String, String, String), _Deeds>{};
    final sorted = [...logs]
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    for (final log in sorted) {
      if (!_isToday(log.timestamp.toDate(), now)) continue;
      for (final (key, quantity) in _deedsOf(log)) {
        final place = '${log.details['area'] ?? log.details['venue'] ?? ''}';
        groups.putIfAbsent((_who(log, names, words), key, place),
            () => _Deeds(log.timestamp.toDate())).add(log.details, quantity);
      }
    }
    // Si hubo más de lo que se lee, la cuenta es un mínimo.
    final plus = logs.length >= maxLogs ? '+' : '';
    return [
      for (final MapEntry(key: (who, key, place), value: deeds)
          in groups.entries)
        BoardLine(
          words.plural(key, deeds.products.length, {
            'count': '${deeds.products.length}$plus',
            'product': deeds.describe(words),
            'place': place,
          }),
          who: who,
          time: deeds.last,
          item: deeds.itemIn(items),
          section: 'reports',
        ),
    ];
  }

  /// Qué se hizo, como clave de texto, y con cuánto.
  static List<(String, num?)> _deedsOf(ActivityLogEntry log) {
    final details = log.details;
    final diff = switch (details['diff']) {
      final num value => value,
      _ => null,
    };
    final returned = switch (details['returned']) {
      final num value => value,
      _ => 0,
    };
    return switch (log.eventType) {
      'AREA_WITHDRAWAL' => [('board_did_withdraw', diff?.abs())],
      'STOCK_CHANGE' when details['source'] == 'PURCHASE_RECEIPT' => [
          ('board_did_purchase', diff)
        ],
      'STOCK_CHANGE' => [('board_did_change', null)],
      'STOCK_TAKE' => [('board_did_count', null)],
      'WASTE_OR_BREAKAGE' => [
          (
            'board_did_waste',
            switch (details['quantity']) {
              final num value => value,
              _ => null,
            }
          )
        ],
      'ITEM_CREATED' || 'INVENTORY_ITEM_CREATED' => [('board_did_add', null)],
      'ITEM_EDITED' || 'INVENTORY_UPDATED' => [('board_did_edit', null)],
      'ITEM_DELETED' => [('board_did_delete', null)],
      'TRANSFER_SENT' => [('board_did_send', diff?.abs())],
      'TRANSFER_RECEIVED' => [
          if (returned <= 0 || (diff ?? 0) > 0) ('board_did_receive', diff),
          if (returned > 0) ('board_did_return', returned),
        ],
      'TRANSFER_CANCELLED' => [('board_did_cancel', diff?.abs())],
      'EQUIPMENT_TRANSFER' => [('board_did_move', null)],
      'MAINTENANCE_REPORTED' => [('board_did_report', null)],
      'CLEANING_DONE' => [('board_did_clean', null)],
      _ => const [],
    };
  }

  /// Nombre de quien lo hizo; si no se sabe, el comienzo de su correo.
  static String _who(
      ActivityLogEntry log, Map<String, String> names, _Words words) {
    final name = names[log.userId]?.trim() ?? '';
    if (name.isNotEmpty) return name;
    final start = (log.userEmail ?? '').split('@').first.trim();
    return start.isEmpty
        ? words.t('pdf_system_user')
        : start[0].toUpperCase() + start.substring(1);
  }
}

/// Lo que una persona hizo hoy de una misma clase.
class _Deeds {
  final DateTime last;

  /// Nombre, cantidad sumada y unidad, por producto.
  final products = <String, (String, num?, String)>{};

  _Deeds(this.last);

  void add(Map<String, dynamic> details, num? quantity) {
    final name = '${details['productName'] ?? '-'}';
    final id = '${details['productId'] ?? details['taskId'] ?? name}';
    final before = products[id]?.$2 ?? 0;
    products[id] = (
      name,
      quantity == null ? null : before + quantity,
      '${details['unit'] ?? ''}',
    );
  }

  String describe(_Words words) {
    final (name, quantity, unit) = products.values.first;
    return quantity == null ? name : words.amount(name, quantity, unit);
  }

  /// La ficha del producto, si fue uno solo y sigue en el local.
  InventoryItem? itemIn(List<InventoryItem> items) {
    if (products.length != 1) return null;
    for (final item in items) {
      if (item.productId == products.keys.single) return item;
    }
    return null;
  }
}

class _Words {
  final String lang;

  const _Words(this.lang);

  String t(String key, [Map<String, Object?>? params]) =>
      AppStrings.translate(lang, key, params);

  String plural(String key, num count, Map<String, Object?> params) =>
      AppStrings.translatePlural(lang, key, count, params);

  String amount(String product, num quantity, String unit) =>
      '$product (${'${formatQuantity(quantity)} $unit'.trim()})';
}
