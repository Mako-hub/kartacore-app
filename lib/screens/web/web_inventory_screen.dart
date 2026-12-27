import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:mi_despensa_app/l10n/app_strings.dart';
import 'package:mi_despensa_app/models/data_models.dart';
import 'package:mi_despensa_app/providers/app_config_provider.dart';
import 'package:mi_despensa_app/providers/inventory_management_provider.dart';
import 'package:mi_despensa_app/providers/product_catalog_provider.dart';
import 'package:mi_despensa_app/screens/web/web_bring_products.dart';
import 'package:mi_despensa_app/screens/web/web_company_stock.dart';
import 'package:mi_despensa_app/screens/web/web_inventory_filters.dart';
import 'package:mi_despensa_app/screens/web/web_inventory_panel.dart';
import 'package:mi_despensa_app/screens/web/web_inventory_table.dart';
import 'package:mi_despensa_app/screens/web/web_print.dart';
import 'package:mi_despensa_app/screens/web/web_product_form.dart';
import 'package:mi_despensa_app/screens/web/web_product_form_fields.dart';
import 'package:mi_despensa_app/screens/web/web_sheet.dart';
import 'package:mi_despensa_app/screens/web/web_side_panel.dart';
import 'package:mi_despensa_app/screens/web/web_ui.dart';
import 'package:mi_despensa_app/services/demo_seed_service.dart';
import 'package:mi_despensa_app/services/firestore_service.dart';
import 'package:mi_despensa_app/theme/web_theme.dart';
import 'package:mi_despensa_app/utils/inventory_query.dart';
import 'package:mi_despensa_app/widgets/area_actions.dart';
import 'package:mi_despensa_app/widgets/inventory_item_actions.dart';
import 'package:mi_despensa_app/widgets/transfer_actions.dart';

/// Inventario de la consola web: tabla con filtros, orden, selección múltiple
/// y panel de detalle. Pensado solo para escritorio.
class WebInventoryScreen extends StatefulWidget {
  final String restaurantId;
  final DateTime Function() now;

  /// Filtro con el que se abre.
  final InventoryQuery initialQuery;

  /// Artículo con el que se abre la ficha al costado.
  final String? initialItemId;

  const WebInventoryScreen({
    super.key,
    required this.restaurantId,
    this.now = DateTime.now,
    this.initialQuery = const InventoryQuery(),
    this.initialItemId,
  });

  @override
  State<WebInventoryScreen> createState() => _WebInventoryScreenState();
}

class _WebInventoryScreenState extends State<WebInventoryScreen> {
  /// Desde este ancho el panel convive con la tabla; si no, la tapa.
  static const double _sidePanelMinWidth = 1240;

  /// Por debajo, las etiquetas QR muestran solo el ícono.
  static const double _labelsMinWidth = 960;

  /// Por debajo, "Traer productos de la empresa" muestra solo el ícono.
  static const double _bringLabelMinWidth = 1240;

  late final _searchController =
      TextEditingController(text: widget.initialQuery.search);
  late InventoryQuery _query = widget.initialQuery;
  Set<String> _selected = const {};
  late String? _openItemId = widget.initialItemId;
  bool _busy = false;
  bool _printing = false;

  /// Ver lo que hay en todos los locales en lugar de este.
  bool _wholeCompany = false;

  /// Buscar un producto con Inventario ya abierto también lleva a él.
  @override
  void didUpdateWidget(WebInventoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.initialQuery, widget.initialQuery)) return;
    _query = widget.initialQuery;
    _searchController.text = _query.search;
    _openItemId = widget.initialItemId;
    _wholeCompany = false;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _notify(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));

  /// Ejecuta [task] bloqueando los botones y avisa el resultado.
  Future<void> _run(Future<String> Function() task, String errorKey) async {
    setState(() => _busy = true);
    try {
      final message = await task();
      if (mounted) _notify(message);
    } catch (e) {
      if (mounted) _notify(context.trRead(errorKey, {'error': e}));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendToPurchases(List<InventoryItem> items) => _run(() async {
        final count = await context
            .read<InventoryManagementProvider>()
            .addItemsToShoppingList(widget.restaurantId, items);
        if (!mounted) return '';
        setState(() => _selected =
            _selected.difference({for (final item in items) item.id}));
        return context.trPluralRead('menus_missing_sent', count);
      }, 'shopping_list_update_error');

  Future<void> _sendToVenue(List<InventoryItem> items) async {
    final sent =
        await TransferActions(widget.restaurantId).send(context, items);
    if (!sent || !mounted) return;
    setState(() =>
        _selected = _selected.difference({for (final item in items) item.id}));
  }

  Future<void> _loadDemo() => _run(() async {
        final count = await DemoSeedService.populateDemoData(
          restaurantId: widget.restaurantId,
          user: context.read<AppConfigProvider>().currentUser,
          firestore: context.read<FirestoreService>(),
          inventory: context.read<InventoryManagementProvider>(),
          catalog: context.read<ProductCatalogProvider>(),
        );
        if (!mounted) return '';
        return context.trRead('demo_items_loaded', {'count': count});
      }, 'demo_items_error');

  Future<void> _printLabels(List<InventoryItemActions> items) async {
    setState(() => _printing = true);
    await printQrLabels(context, items);
    if (mounted) setState(() => _printing = false);
  }

  void _addProduct() =>
      showWebProductForm(context, restaurantId: widget.restaurantId);

  void _bringProducts() => showBringProducts(context, widget.restaurantId);

  /// Quita [product] de todos los locales. Si alguno lo tiene cargado no se
  /// quita: ahí hay stock. Se archiva, así el historial conserva el nombre.
  Future<void> _removeFromCompany(Product product) async {
    if (!await confirmRemoveCompanyProduct(context, product.name) || !mounted) {
      return;
    }
    final config = context.read<AppConfigProvider>();
    final firestore = context.read<FirestoreService>();
    await _run(() async {
      final companyId = config.selectedRestaurant?.companyId;
      final venues = [
        for (final venue in config.venues)
          if (venue.companyId == companyId) venue,
      ];
      final stock = await firestore.getCompanyStock(
          widget.restaurantId, [for (final venue in venues) venue.id]);
      final using = [
        for (final venue in venues)
          if (stock[venue.id]?.any((item) => item.productId == product.id) ??
              false)
            venue.name,
      ];
      if (using.isEmpty) {
        await firestore.createProduct(
            product.copyWith(isArchived: true), widget.restaurantId);
      }
      if (!mounted) return '';
      return using.isEmpty
          ? context.trRead('company_product_removed', {'name': product.name})
          : context.trRead('company_product_in_use',
              {'name': product.name, 'venues': using.join(', ')});
    }, 'error_with_detail');
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() => _query = _query.withoutFilters());
  }

  void _toggle(String id) => setState(() => _selected = _selected.contains(id)
      ? ({..._selected}..remove(id))
      : {..._selected, id});

  @override
  Widget build(BuildContext context) {
    final config = context.watch<AppConfigProvider>();
    final inventory = context.watch<InventoryManagementProvider>();
    final categories = context.watch<ProductCatalogProvider>().categories;
    final canAdjust = config.canAdjustStock(widget.restaurantId);
    final canManage = config.canManageRestaurant(widget.restaurantId);
    final canSend = TransferActions.canSend(context, widget.restaurantId);
    final canWithdraw = AreaActions.canWithdraw(context, widget.restaurantId);
    // Los otros locales los ve quien puede pedirles o mandarles stock.
    final wholeCompany = canSend && _wholeCompany;
    final now = widget.now();
    final names = InventoryNames(
      locations: {for (final l in inventory.locations) l.id: l.name},
      categories: {for (final c in categories) c.id: c.name},
      suppliers: {for (final s in inventory.suppliers) s.id: s.name},
    );

    final all = inventory.inventoryItems;
    final visible = _query.apply(all, names, now);
    final missing = inventory.unloadedProducts;
    final unloaded = _query.applyToCatalog(missing);
    // Lo marcado que un filtro oculta no se manda, pero sigue marcado.
    final selected = [
      for (final item in visible)
        if (_selected.contains(item.id)) item,
    ];
    final open = all.where((item) => item.id == _openItemId).firstOrNull;

    InventoryItemActions actionsFor(InventoryItem item) => InventoryItemActions(
          item: item,
          restaurantId: widget.restaurantId,
          locationName: names.locations[item.locationId],
        );

    final table = WebInventoryTable(
      items: visible,
      unloaded: unloaded,
      onLoad: canManage
          ? (product) =>
              showBringProducts(context, widget.restaurantId, product: product)
          : null,
      onRemove:
          config.isCompanyAdmin(config.selectedRestaurant?.companyId) && !_busy
              ? _removeFromCompany
              : null,
      names: names,
      now: now,
      query: _query,
      selectedIds: _selected,
      openItemId: open?.id,
      canAdjust: canAdjust,
      canManage: canManage,
      canSend: canSend,
      canSeeCosts: config.canSeeCosts,
      actionsFor: actionsFor,
      onSort: (column) => setState(() => _query = _query.sortedBy(column)),
      onToggle: _toggle,
      onToggleAll: (select) => setState(() {
        final ids = {for (final item in visible) item.id};
        _selected = select ? _selected.union(ids) : _selected.difference(ids);
      }),
      onOpen: (item) =>
          setState(() => _openItemId = item.id == _openItemId ? null : item.id),
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (_, constraints) => WebSheetHeader(
              title: context.tr('nav_inventory'),
              count: all.isEmpty || wholeCompany
                  ? null
                  : context.trPlural('items_singular_plural', visible.length),
              actions: selected.isNotEmpty && !wholeCompany
                  ? _selectionActions(
                      selected,
                      actionsFor,
                      canSend: canSend,
                      narrow: constraints.maxWidth < _labelsMinWidth,
                    )
                  : [
                      if (canSend)
                        WebSegmentedControl<bool>(
                          segments: [
                            WebSegment(
                              value: false,
                              label: context.tr('inventory_scope_venue'),
                            ),
                            WebSegment(
                              value: true,
                              label: context.tr('inventory_scope_company'),
                            ),
                          ],
                          selected: wholeCompany,
                          onChanged: (value) =>
                              setState(() => _wholeCompany = value),
                        ),
                      if (all.isNotEmpty && !wholeCompany && canWithdraw)
                        WebButton(
                          icon: Icons.move_down_rounded,
                          label: context.tr('withdraw_btn'),
                          onPressed: () => AreaActions(widget.restaurantId)
                              .withdraw(this.context),
                        ),
                      if (all.isNotEmpty && !wholeCompany)
                        WebPrintButton(
                          dense: false,
                          iconOnly:
                              canSend && constraints.maxWidth < _labelsMinWidth,
                          enabled: visible.isNotEmpty,
                          sheet: () => inventoryPrintSheet(
                            items: visible,
                            names: names,
                            query: _query,
                            lang: context.langCodeRead,
                            showCosts: config.canSeeCosts,
                          ),
                        ),
                      if (missing.isNotEmpty && canSend && !wholeCompany)
                        WebButton(
                          icon: Icons.playlist_add_rounded,
                          label: context.tr('bring_products'),
                          iconOnly: constraints.maxWidth < _bringLabelMinWidth,
                          onPressed: _bringProducts,
                        ),
                      if (canManage)
                        WebPrimaryButton(
                          icon: Icons.add_rounded,
                          label: context.tr('add_product_title'),
                          onPressed: _addProduct,
                        ),
                    ],
            ),
          ),
          if (wholeCompany)
            Expanded(
              child: WebCompanyStock(restaurantId: widget.restaurantId),
            )
          else if (all.isEmpty && missing.isEmpty)
            Padding(
              padding: WebColors.pagePadding,
              child: _buildEmpty(inventory, canManage),
            )
          else ...[
            _buildTiles(all, now),
            WebInventoryFilters(
              query: _query,
              searchController: _searchController,
              names: names,
              stations: {
                for (final item in all)
                  if (item.station?.isNotEmpty ?? false) item.station!,
              },
              onChanged: (query) => setState(() => _query = query),
              onClear: _clearFilters,
            ),
            Expanded(
              child: WebSidePanelLayout(
                sideBySideMinWidth: _sidePanelMinWidth,
                panel: open == null
                    ? null
                    : WebInventoryPanel(
                        key: ValueKey('panel_${open.id}'),
                        item: open,
                        names: names,
                        now: now,
                        canAdjust: canAdjust,
                        canManage: canManage,
                        canSend: canSend,
                        actions: actionsFor(open),
                        onClose: () => setState(() => _openItemId = null),
                      ),
                child: visible.isEmpty && unloaded.isEmpty
                    ? _buildNoResults()
                    : table,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Cada número es lo que se ve al tocarlo, con los demás filtros puestos.
  Widget _buildTiles(List<InventoryItem> all, DateTime now) => WebSheetTiles(
        tiles: [
          for (final (value, label, icon, color) in [
            (
              StockFilter.all,
              'web_inv_tile_total',
              Icons.inventory_2_outlined,
              null,
            ),
            (
              StockFilter.inStock,
              'web_inv_tile_in_stock',
              Icons.check_circle_outline_rounded,
              WebPalette.success(context),
            ),
            (
              StockFilter.low,
              'filter_low',
              Icons.warning_amber_rounded,
              WebPalette.warning(context)
            ),
            (
              StockFilter.out,
              'web_inv_tile_out',
              Icons.remove_shopping_cart_outlined,
              WebPalette.danger(context)
            ),
            (
              StockFilter.expiring,
              'filter_expiring',
              Icons.event_outlined,
              WebPalette.info(context)
            ),
          ])
            WebSheetTile(
              label: context.tr(label),
              value: '${_query.copyWith(stock: value).count(all, now)}',
              icon: icon,
              color: color,
              active: _query.stock == value,
              onTap: () =>
                  setState(() => _query = _query.copyWith(stock: value)),
            ),
        ],
      );

  /// Con algo marcado, las acciones en lote toman el lugar de "Agregar".
  List<Widget> _selectionActions(
    List<InventoryItem> selected,
    InventoryItemActions Function(InventoryItem item) actionsFor, {
    required bool canSend,
    required bool narrow,
  }) =>
      [
        Text(
          context.trPlural('web_inv_selected', selected.length),
          style: webMono(
            context,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: WebPalette.primaryInk(context),
          ),
        ),
        WebPrimaryButton(
          icon: Icons.add_shopping_cart_rounded,
          label: context.tr('web_inv_send_to_purchases'),
          enabled: !_busy,
          onPressed: () => _sendToPurchases(selected),
        ),
        if (canSend)
          WebButton(
            icon: Icons.local_shipping_outlined,
            iconOnly: narrow,
            label: context.tr('transfer_send'),
            onPressed: () => _sendToVenue(selected),
          ),
        WebButton(
          icon: Icons.qr_code_2_rounded,
          iconOnly: narrow,
          label: context.tr('print_labels_title'),
          enabled: !_printing,
          onPressed: () =>
              _printLabels([for (final item in selected) actionsFor(item)]),
        ),
        WebButton(
          label: context.tr('web_inv_clear_selection'),
          onPressed: () => setState(() => _selected = const {}),
        ),
      ];

  Widget _buildNoResults() => Container(
        alignment: Alignment.topCenter,
        padding: const EdgeInsets.all(16),
        child: WebEmptyPanel(
          icon: Icons.search_off_rounded,
          title: context.tr('no_results_title'),
          message: context.tr('no_results_msg'),
          action: WebButton(
            label: context.tr('clear_filters'),
            onPressed: _clearFilters,
          ),
        ),
      );

  Widget _buildEmpty(InventoryManagementProvider inventory, bool canManage) {
    if (inventory.isLoading) {
      return Column(
        children: [
          for (var i = 0; i < 6; i++) ...const [
            WebSkeleton(height: 44),
            SizedBox(height: 6),
          ],
        ],
      );
    }
    final error = inventory.error;
    if (error != null) {
      return WebEmptyPanel(icon: Icons.cloud_off_rounded, title: error);
    }
    return WebEmptyPanel(
      icon: Icons.inventory_2_outlined,
      title: context.tr('inventory_empty_title'),
      message: context.tr('inventory_empty_msg'),
      action: canManage
          ? WebButton(
              icon: Icons.auto_awesome_outlined,
              label: context.tr('load_demo_items'),
              enabled: !_busy,
              onPressed: _loadDemo,
            )
          : null,
    );
  }
}
