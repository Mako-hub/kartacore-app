import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:mi_despensa_app/l10n/app_strings.dart';
import 'package:mi_despensa_app/models/data_models.dart';
import 'package:mi_despensa_app/providers/inventory_management_provider.dart';
import 'package:mi_despensa_app/screens/web/web_column_fit.dart';
import 'package:mi_despensa_app/screens/web/web_data_table.dart';
import 'package:mi_despensa_app/screens/web/web_print.dart';
import 'package:mi_despensa_app/screens/web/web_product_form.dart';
import 'package:mi_despensa_app/screens/web/web_sheet.dart';
import 'package:mi_despensa_app/screens/web/web_stock_stepper.dart';
import 'package:mi_despensa_app/screens/web/web_ui.dart';
import 'package:mi_despensa_app/theme/web_theme.dart';
import 'package:mi_despensa_app/utils/currency.dart';
import 'package:mi_despensa_app/utils/inventory_query.dart';
import 'package:mi_despensa_app/widgets/inventory_item_actions.dart';
import 'package:mi_despensa_app/widgets/transfer_actions.dart';

String stockStatusLabel(String lang, StockStatus status) => switch (status) {
      StockStatus.maintenance =>
        AppStrings.translate(lang, 'status_in_maintenance'),
      StockStatus.outOfStock ||
      StockStatus.outOfService86 =>
        AppStrings.translate(lang, 'status_out_of_stock'),
      StockStatus.low => AppStrings.translate(lang, 'status_low_stock'),
      StockStatus.ok => AppStrings.translate(lang, 'web_inv_status_ok'),
    };

Color _statusColor(BuildContext context, StockStatus status) =>
    switch (status) {
      StockStatus.ok => WebPalette.success(context),
      StockStatus.low => WebPalette.warning(context),
      _ => WebPalette.danger(context),
    };

/// Badge de situación; null cuando el stock está normal.
Widget? webStockBadge(BuildContext context, InventoryItem item) {
  final status = StockStatus.of(item);
  if (status == StockStatus.ok) return null;
  return WebBadge(
    text: stockStatusLabel(context.langCode, status),
    dot: false,
    fill: status == StockStatus.low
        ? WebPalette.warningSoft(context)
        : WebPalette.dangerSoft(context),
    textColor: _statusColor(context, status),
  );
}

/// La situación como texto de color, para las planillas.
Widget webStockStatus(BuildContext context, InventoryItem item) {
  final status = StockStatus.of(item);
  return WebSheetStatus(
    stockStatusLabel(context.langCode, status),
    color: _statusColor(context, status),
  );
}

/// Color del vencimiento: rojo si pasó, ámbar si es en los próximos días.
Color webExpiryColor(BuildContext context, InventoryItem item, DateTime now) {
  final days = daysToExpiry(item, now);
  if (days == null || days > InventoryQuery.expiringDays) {
    return WebPalette.ink2(context);
  }
  return days < 0 ? WebPalette.danger(context) : WebPalette.warning(context);
}

String moneyText(String lang, double value) =>
    withCurrency(NumberFormat('#,##0', lang).format(value));

String webMoney(BuildContext context, double value) =>
    moneyText(context.langCode, value);

/// Con signo adelante del símbolo: −$120, +$80.
String webSignedMoney(BuildContext context, double value) {
  final amount = webMoney(context, value.abs());
  if (value == 0) return amount;
  return '${value < 0 ? '−' : '+'}$amount';
}

class _Column {
  final InventorySort sort;
  final String label;
  final bool alignEnd;

  const _Column(
    this.sort,
    this.label, {
    this.alignEnd = false,
  });

  bool get isText => switch (sort) {
        InventorySort.product ||
        InventorySort.location ||
        InventorySort.category ||
        InventorySort.supplier =>
          true,
        _ => false,
      };

  Widget wrap(Widget child, double width) => SizedBox(
        width: width,
        child: WebSheetCell.text(alignEnd: alignEnd, child: child),
      );
}

class WebInventoryTable extends StatelessWidget {
  static const double _menuWidth = 32;

  /// La cantidad con sus botones de más y menos.
  static const double _stepperWidth = 150;

  /// Cada ícono al lado del nombre, con su separación.
  static const double _iconWidth = 19;

  /// Por debajo, categoría y proveedor quedan solo en el panel de detalle.
  static const double _allColumnsMinWidth = 960;

  static const _columns = [
    _Column(InventorySort.product, 'web_inv_col_product'),
    _Column(InventorySort.status, 'web_col_status'),
    _Column(InventorySort.stock, 'web_inv_col_stock'),
    _Column(InventorySort.minimum, 'web_inv_col_min', alignEnd: true),
    _Column(InventorySort.location, 'filter_location'),
    _Column(InventorySort.category, 'filter_category'),
    _Column(InventorySort.supplier, 'web_inv_col_supplier'),
    _Column(InventorySort.expiry, 'expiry_date_label'),
    _Column(InventorySort.value, 'web_inv_col_value', alignEnd: true),
  ];

  final List<InventoryItem> items;

  /// Productos de la empresa que este local no cargó: van al final, en cero.
  final List<Product> unloaded;

  /// Cargar uno de [unloaded]; null si no puede.
  final ValueChanged<Product>? onLoad;

  /// Quitar uno de [unloaded] de toda la empresa; null si no puede.
  final ValueChanged<Product>? onRemove;
  final InventoryNames names;
  final DateTime now;
  final InventoryQuery query;
  final Set<String> selectedIds;
  final String? openItemId;
  final bool canAdjust;
  final bool canManage;
  final bool canSend;
  final bool canSeeCosts;
  final InventoryItemActions Function(InventoryItem item) actionsFor;
  final ValueChanged<InventorySort> onSort;
  final ValueChanged<String> onToggle;
  final ValueChanged<bool> onToggleAll;
  final ValueChanged<InventoryItem> onOpen;

  const WebInventoryTable({
    super.key,
    required this.items,
    this.unloaded = const [],
    this.onLoad,
    this.onRemove,
    required this.names,
    required this.now,
    required this.query,
    required this.selectedIds,
    required this.openItemId,
    required this.canAdjust,
    required this.canManage,
    this.canSend = false,
    required this.canSeeCosts,
    required this.actionsFor,
    required this.onSort,
    required this.onToggle,
    required this.onToggleAll,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) => Material(
        color: WebPalette.surface(context),
        child: WebFitBuilder(
          builder: (context, constraints) {
            final shown = [
              for (final column in _columns)
                if ((canSeeCosts || column.sort != InventorySort.value) &&
                    (constraints.maxWidth >= _allColumnsMinWidth ||
                        (column.sort != InventorySort.category &&
                            column.sort != InventorySort.supplier)))
                  column,
            ];
            final widths = WebColumnFit.distribute(
              [
                for (final column in shown)
                  (width: _widthOf(context, column), shrinks: column.isText),
              ],
              constraints.maxWidth - WebSheetCheckbox.width - _menuWidth,
            );
            final columns = [
              for (final (index, column) in shown.indexed)
                (column, widths[index]),
            ];
            return Column(
              children: [
                _buildHeader(context, columns),
                Expanded(
                  child: WebSheetRules(
                    child: ListView.builder(
                      itemExtent: WebSheet.rowHeight,
                      itemCount: items.length + unloaded.length,
                      itemBuilder: (context, index) => index < items.length
                          ? _buildRow(context, columns, index)
                          : _buildUnloaded(context, columns, index),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      );

  double _widthOf(BuildContext context, _Column column) {
    double texts(String? Function(InventoryItem item) textOf,
            {bool mono = false}) =>
        WebColumnFit.widest(
          context,
          [for (final item in items) textOf(item) ?? '—'],
          WebCellText.styleOf(context, mono: mono),
        );
    final content = switch (column.sort) {
      InventorySort.product => _productWidth(context),
      InventorySort.status => WebColumnFit.widest(
          context,
          [
            for (final item in items)
              stockStatusLabel(context.langCode, StockStatus.of(item)),
            if (unloaded.isNotEmpty) context.tr('inventory_not_loaded'),
          ].map((text) => text.toUpperCase()),
          WebSheetStatus.styleOf(context),
        ),
      InventorySort.stock =>
        _stepperWidth - WebSheetCell.textPadding.horizontal,
      InventorySort.minimum => texts(_minimumText, mono: true),
      InventorySort.location => texts(names.location),
      InventorySort.category => texts(names.category),
      InventorySort.supplier => texts(names.supplier),
      InventorySort.expiry =>
        texts((item) => _expiryText(context, item), mono: true),
      InventorySort.value =>
        texts((item) => _valueText(context, item), mono: true),
    };
    return WebColumnFit.column(context, context.tr(column.label), content);
  }

  double _productWidth(BuildContext context) {
    final inventory = context.watch<InventoryManagementProvider>();
    final namesByIcons = <int, List<String>>{};
    for (final item in items) {
      final icons = (item.onShoppingList ? 1 : 0) +
          (inventory.onTheWay(item.id) > 0 ? 1 : 0);
      (namesByIcons[icons] ??= []).add(item.productName);
    }
    final style = WebCellText.styleOf(context, strong: true);
    return [
      WebColumnFit.widest(
          context, [for (final product in unloaded) product.name], style),
      for (final MapEntry(key: icons, value: names) in namesByIcons.entries)
        WebColumnFit.widest(context, names, style) + icons * _iconWidth,
    ].reduce(math.max);
  }

  String _minimumText(InventoryItem item) =>
      InventoryItemActions.formatQuantity(item.minimumStockLevel);

  String? _expiryText(BuildContext context, InventoryItem item) =>
      switch (item.expiryDate) {
        final date? => DateFormat.yMd(context.langCode).format(date.toDate()),
        null => null,
      };

  String? _valueText(BuildContext context, InventoryItem item) =>
      switch (stockValue(item)) {
        final value? => webMoney(context, value),
        null => null,
      };

  Widget _buildHeader(BuildContext context, List<(_Column, double)> columns) {
    final count = items.where((item) => selectedIds.contains(item.id)).length;
    return WebSheetHeaderRow(
      children: [
        SizedBox(
          width: WebSheetCheckbox.width,
          child: WebSheetCell(
            child: canAdjust
                ? WebSheetSelectAll(
                    selected: count,
                    total: items.length,
                    onChanged: onToggleAll,
                  )
                : null,
          ),
        ),
        for (final (column, width) in columns)
          column.wrap(
            WebSheetHeaderLabel(
              context.tr(column.label),
              active: query.sort == column.sort,
              ascending: query.ascending,
              onTap: () => onSort(column.sort),
            ),
            width,
          ),
        const SizedBox(width: _menuWidth),
      ],
    );
  }

  Widget _buildRow(
      BuildContext context, List<(_Column, double)> columns, int index) {
    final item = items[index];
    final selected = selectedIds.contains(item.id);
    return Material(
      key: ValueKey(item.id),
      color: WebSheet.rowColor(
        context,
        index,
        highlighted: item.id == openItemId || selected,
      ),
      shape: Border(bottom: BorderSide(color: WebSheet.rowLine(context))),
      child: InkWell(
        onTap: () => onOpen(item),
        hoverColor: WebPalette.primary(context).withValues(alpha: 0.1),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: WebSheetCheckbox.width,
              child: WebSheetCell(
                child: canAdjust
                    ? WebSheetCheckbox(
                        value: selected, onChanged: () => onToggle(item.id))
                    : null,
              ),
            ),
            for (final (column, width) in columns)
              column.wrap(_buildCell(context, column.sort, item), width),
            SizedBox(
              width: _menuWidth,
              child: _RowMenu(
                item: item,
                actions: actionsFor(item),
                canAdjust: canAdjust,
                canManage: canManage,
                canSend: canSend,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUnloaded(
      BuildContext context, List<(_Column, double)> columns, int index) {
    final product = unloaded[index - items.length];
    final onLoad = this.onLoad;
    final onRemove = this.onRemove;
    Widget cell(InventorySort column) => switch (column) {
          InventorySort.product => Text(
              product.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: webSans(context,
                  fontSize: 12.5, color: WebPalette.muted(context)),
            ),
          InventorySort.status => WebSheetStatus(
              context.tr('inventory_not_loaded'),
              color: WebPalette.muted(context),
            ),
          InventorySort.stock => WebCellText('0 ${product.unit}',
              color: WebPalette.muted(context), mono: true),
          _ => const WebCellText(null),
        };
    return Material(
      key: ValueKey('unloaded_${product.id}'),
      color: WebSheet.rowColor(context, index),
      shape: Border(bottom: BorderSide(color: WebSheet.rowLine(context))),
      child: InkWell(
        onTap: onLoad == null ? null : () => onLoad(product),
        hoverColor: WebPalette.primary(context).withValues(alpha: 0.1),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(
                width: WebSheetCheckbox.width, child: WebSheetCell()),
            for (final (column, width) in columns)
              column.wrap(cell(column.sort), width),
            SizedBox(
              width: _menuWidth,
              child: onRemove == null
                  ? null
                  : PopupMenuButton<void>(
                      tooltip: context.tr('web_inv_more_actions'),
                      padding: EdgeInsets.zero,
                      itemBuilder: (context) => [
                        PopupMenuItem(
                          onTap: () => onRemove(product),
                          child: Text(
                            context.trRead('company_product_remove'),
                            style: TextStyle(color: WebPalette.danger(context)),
                          ),
                        ),
                      ],
                      child: Center(
                        child: Icon(Icons.more_horiz_rounded,
                            size: 15, color: WebPalette.muted(context)),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCell(
      BuildContext context, InventorySort column, InventoryItem item) {
    return switch (column) {
      InventorySort.product => _buildProduct(context, item),
      InventorySort.status => webStockStatus(context, item),
      InventorySort.stock => WebStockStepper(
          item: item,
          actions: actionsFor(item),
          enabled: canAdjust,
          dense: true,
        ),
      InventorySort.minimum => WebCellText(_minimumText(item), mono: true),
      InventorySort.location =>
        WebCellText(names.location(item), tooltip: true),
      InventorySort.category =>
        WebCellText(names.category(item), tooltip: true),
      InventorySort.supplier =>
        WebCellText(names.supplier(item), tooltip: true),
      InventorySort.expiry => WebCellText(_expiryText(context, item),
          color: webExpiryColor(context, item, now), mono: true),
      InventorySort.value => WebCellText(_valueText(context, item), mono: true),
    };
  }

  Widget _buildProduct(BuildContext context, InventoryItem item) {
    return Row(
      children: [
        Flexible(
          child: Tooltip(
            message: item.productName,
            waitDuration: const Duration(milliseconds: 600),
            child: Text(
              item.productName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: webSans(
                context,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: WebPalette.ink2(context),
              ),
            ),
          ),
        ),
        if (item.onShoppingList) ...[
          const SizedBox(width: 6),
          Tooltip(
            message: context.tr('on_shopping_list_check'),
            child: Icon(Icons.shopping_bag_outlined,
                size: 13, color: WebPalette.primary(context)),
          ),
        ],
        if (context.watch<InventoryManagementProvider>().onTheWay(item.id)
            case final arriving when arriving > 0) ...[
          const SizedBox(width: 6),
          Tooltip(
            message: context.tr('item_on_the_way', {
              'quantity': '${formatQuantity(arriving)} ${item.inventoryUnit}',
            }),
            child: Icon(Icons.local_shipping_outlined,
                size: 13, color: WebPalette.info(context)),
          ),
        ],
      ],
    );
  }
}

class _RowMenu extends StatelessWidget {
  final InventoryItem item;
  final InventoryItemActions actions;
  final bool canAdjust;
  final bool canManage;
  final bool canSend;

  const _RowMenu({
    required this.item,
    required this.actions,
    required this.canAdjust,
    required this.canManage,
    this.canSend = false,
  });

  @override
  Widget build(BuildContext context) {
    PopupMenuItem<void Function(BuildContext)> entry(
            String label, void Function(BuildContext) action,
            {Color? color}) =>
        PopupMenuItem(
          value: action,
          child: Text(context.trRead(label), style: TextStyle(color: color)),
        );

    return PopupMenuButton<void Function(BuildContext)>(
      tooltip: context.tr('web_inv_more_actions'),
      padding: EdgeInsets.zero,
      child: Center(
        child: Icon(
          Icons.more_horiz_rounded,
          size: 15,
          color: WebPalette.muted(context),
        ),
      ),
      // El de la pantalla: el de la fila deja de existir si se elimina el ítem.
      onSelected: (action) => action(Scaffold.of(context).context),
      itemBuilder: (_) => [
        if (canAdjust) ...[
          entry(item.onShoppingList ? 'remove_from_list_tooltip' : 'order_btn',
              (c) => actions.toggleShoppingList(c, !item.onShoppingList)),
          entry('action_record_waste', actions.recordWaste),
          entry(item.isOutOfService86 ? 'action_unmark_86' : 'action_mark_86',
              actions.toggle86),
        ],
        if (canSend && item.quantity > 0)
          entry('transfer_send',
              (c) => TransferActions(actions.restaurantId).send(c, [item])),
        entry('action_print_qr', (c) => printQrLabels(c, [actions])),
        if (canManage) ...[
          entry('action_edit_item', (c) async {
            await showWebProductForm(c,
                restaurantId: actions.restaurantId, existingItem: item);
            actions.onUpdate?.call();
          }),
          entry('action_delete_item', actions.delete,
              color: WebPalette.danger(context)),
        ],
      ],
    );
  }
}
