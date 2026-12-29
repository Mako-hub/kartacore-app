import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mi_despensa_app/l10n/app_strings.dart';
import 'package:mi_despensa_app/models/data_models.dart';
import 'package:mi_despensa_app/providers/app_config_provider.dart';
import 'package:mi_despensa_app/providers/inventory_management_provider.dart';
import 'package:mi_despensa_app/providers/product_catalog_provider.dart';
import 'package:mi_despensa_app/screens/web/web_filters.dart';
import 'package:mi_despensa_app/screens/web/web_product_form_fields.dart';
import 'package:mi_despensa_app/screens/web/web_sheet.dart';
import 'package:mi_despensa_app/screens/web/web_table_page.dart';
import 'package:mi_despensa_app/screens/web/web_ui.dart';
import 'package:mi_despensa_app/services/firestore_service.dart';
import 'package:mi_despensa_app/theme/web_theme.dart';
import 'package:mi_despensa_app/utils/company_catalog.dart';
import 'package:mi_despensa_app/utils/inventory_query.dart';
import 'package:mi_despensa_app/utils/validators.dart';
import 'package:provider/provider.dart';

/// Abre la lista de productos de la empresa que faltan en [restaurantId].
///
/// Con [product] se abre buscándolo, listo para escribir cuánto hay.
Future<void> showBringProducts(
  BuildContext context,
  String restaurantId, {
  Product? product,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => WebBringProducts(
        restaurantId: restaurantId,
        firestore: context.read<FirestoreService>(),
        product: product,
      ),
    );

/// Carga de una vez los productos de la empresa que este local ya tiene en el
/// estante: se escribe cuánto hay y lo que queda vacío no se agrega.
class WebBringProducts extends StatefulWidget {
  final String restaurantId;
  final FirestoreService firestore;
  final Product? product;

  const WebBringProducts({
    super.key,
    required this.restaurantId,
    required this.firestore,
    this.product,
  });

  @override
  State<WebBringProducts> createState() => _WebBringProductsState();
}

class _WebBringProductsState extends State<WebBringProducts> {
  static const double _maxWidth = 720;
  static const double _maxHeight = 720;
  static const double _quantityWidth = 110;
  static const double _unitWidth = 90;

  /// Espera antes de avisar que el servidor no responde.
  static const _slowAfter = Duration(seconds: 8);

  /// Lo escrito, por producto. Sigue ahí aunque el buscador lo oculte.
  final _quantities = <String, TextEditingController>{};

  /// Productos de la empresa; null mientras cargan.
  List<Product>? _products;

  /// El mismo producto en otro local, por id de producto.
  Map<String, InventoryItem> _examples = const {};
  late String _search = widget.product?.name ?? '';
  late final _searchController = TextEditingController(text: _search);

  /// Dónde se guarda todo lo que se carga junto; null = sin ubicación.
  String? _locationId;
  bool _loadFailed = false;
  String? _saveError;
  bool _saving = false;

  /// Ya se envió todo, pero no llega la respuesta: se puede cerrar.
  bool _slow = false;
  Timer? _slowTimer;

  @override
  void initState() {
    super.initState();
    // El catálogo avisa al empezar a cargar, y acá se está dibujando.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    _searchController.dispose();
    for (final controller in _quantities.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final catalog = context.read<ProductCatalogProvider>();
    final venues = context.read<InventoryManagementProvider>().otherVenues;
    setState(() => _loadFailed = false);
    try {
      final (products, _, stock) = await (
        widget.firestore.getAllProducts(widget.restaurantId),
        catalog.loadCategories(widget.restaurantId),
        widget.firestore.getCompanyStock(
            widget.restaurantId, [for (final venue in venues) venue.id]),
      ).wait;
      if (!mounted) return;
      // Sin las categorías de este local se crearían repetidas.
      if (catalog.error case final error?) throw Exception(error);
      setState(() {
        _products = products;
        _examples = {
          for (final items in stock.values)
            for (final item in items) item.productId: item,
        };
      });
    } catch (e) {
      debugPrint('Failed to load company products: $e');
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  TextEditingController _controllerOf(Product product) =>
      _quantities.putIfAbsent(product.id, TextEditingController.new);

  String _textOf(Product product) => _quantities[product.id]?.text.trim() ?? '';

  /// Cuánto se escribió de [product]; null si no es una cantidad.
  double? _quantityOf(Product product) =>
      FormValidators.parseLocalizedDouble(_textOf(product));

  bool _isInvalid(Product product) =>
      _textOf(product).isNotEmpty && _quantityOf(product) == null;

  Future<void> _close({required bool hasChanges}) async {
    if (_saving && !_slow) return;
    if (!_slow && hasChanges && !await confirmDiscardChanges(context)) return;
    if (mounted) Navigator.pop(context);
  }

  /// Sin conexión, Firestore espera sin fallar: pasado un rato se avisa y se
  /// deja cerrar, porque lo enviado ya está en cola.
  void _watchForSlowServer() {
    _slowTimer = Timer(_slowAfter, () {
      if (mounted && _saving) setState(() => _slow = true);
    });
  }

  /// Categoría de este local para cada producto; las que faltan se crean.
  Future<Map<String, String>> _categoriesFor(
    List<Product> products,
    ProductCatalogProvider catalog,
    AppUser? user,
  ) async {
    final ids = <String, String>{};
    for (final product in products) {
      final name = product.categoryName?.trim() ?? '';
      final id = catalog.categoryIdFor(product) ??
          (name.isEmpty
              ? null
              : (await catalog.addCategory(name, widget.restaurantId, null,
                      userEmail: user?.email, userId: user?.uid))
                  .id);
      if (id != null) ids[product.id] = id;
    }
    return ids;
  }

  Future<void> _save(List<Product> filled) async {
    final inventory = context.read<InventoryManagementProvider>();
    final catalog = context.read<ProductCatalogProvider>();
    final user = context.read<AppConfigProvider>().currentUser;
    final messenger = ScaffoldMessenger.of(context);
    final locationId = _locationId;
    final quantities = {
      for (final product in filled) product: _quantityOf(product)!,
    };
    setState(() {
      _saving = true;
      _saveError = null;
    });
    String? error;
    try {
      final categories = await _categoriesFor(filled, catalog, user);
      if (!mounted) return;
      _watchForSlowServer();
      // Todos a la vez: si se corta la conexión, quedan todos en cola.
      final failures = await Future.wait([
        for (final MapEntry(key: product, value: quantity)
            in quantities.entries)
          _add(
            inventory,
            itemFromCatalog(
              product,
              quantity: quantity,
              locationId: locationId,
              categoryId: categories[product.id],
              example: _examples[product.id],
            ),
            user,
          ),
      ]);
      error = failures.nonNulls.firstOrNull;
    } catch (e) {
      error = '$e';
    }
    _slowTimer?.cancel();
    if (!mounted) return;
    if (error == null) {
      final done = context.trPluralRead('bring_done', filled.length);
      Navigator.pop(context);
      messenger.showSnackBar(SnackBar(content: Text(done)));
      return;
    }
    // Los que entraron ya salieron de la lista; quedan los que fallaron.
    setState(() {
      _saving = false;
      _slow = false;
      _saveError = error;
    });
  }

  /// Agrega [item] y devuelve el error, si hubo.
  Future<String?> _add(
    InventoryManagementProvider inventory,
    InventoryItem item,
    AppUser? user,
  ) async {
    try {
      await inventory.addInventoryItem(item, widget.restaurantId,
          userEmail: user?.email, userId: user?.uid);
      return null;
    } catch (e) {
      return '$e';
    }
  }

  @override
  Widget build(BuildContext context) {
    final inventory = context.watch<InventoryManagementProvider>();
    final products = _products;
    final missing =
        productsMissingFrom(inventory.inventoryItems, products ?? const []);
    final written = [
      for (final product in missing)
        if (_textOf(product).isNotEmpty) product,
    ];
    final canSave = written.isNotEmpty && !written.any(_isInvalid);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close(hasChanges: written.isNotEmpty);
      },
      child: Dialog(
        insetPadding: const EdgeInsets.all(16),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints:
              const BoxConstraints(maxWidth: _maxWidth, maxHeight: _maxHeight),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(inventory.locations),
              SizedBox(
                height: 2,
                child: _saving ? const LinearProgressIndicator() : null,
              ),
              Expanded(
                child: switch (products) {
                  _ when _loadFailed => WebTableEmpty(
                      icon: Icons.cloud_off_rounded,
                      title: context.tr('bring_load_error'),
                    ),
                  null => const WebTableLoading(),
                  _ => _buildList(missing),
                },
              ),
              _buildFooter(written, canSave: canSave),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(List<InventoryLocation> locations) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('bring_products'),
              style: webSans(context,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: WebPalette.title(context)),
            ),
            const SizedBox(height: 4),
            Text(
              context.tr('bring_hint'),
              style: webSans(context,
                  fontSize: 12, color: WebPalette.muted(context)),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                WebSearchField(
                  width: 280,
                  controller: _searchController,
                  onChanged: (text) => setState(() => _search = text),
                ),
                const SizedBox(width: 8),
                if (locations.isNotEmpty)
                  IgnorePointer(
                    ignoring: _saving,
                    child: WebFilterMenu(
                      label: context.tr('filter_location'),
                      allLabel: context.tr('no_location_short'),
                      options: {for (final l in locations) l.id: l.name},
                      selected: _locationId,
                      onSelected: (id) => setState(() => _locationId = id),
                    ),
                  ),
              ],
            ),
          ],
        ),
      );

  Widget _buildList(List<Product> missing) {
    if (missing.isEmpty) {
      return WebTableEmpty(
        icon: Icons.check_circle_outline_rounded,
        title: context.tr('bring_nothing'),
      );
    }
    final search = InventoryQuery.fold(_search.trim());
    final visible = [
      for (final product in missing)
        if (InventoryQuery.fold(product.name).contains(search) ||
            (product.barcode ?? '').contains(_search.trim()))
          product,
    ];
    if (visible.isEmpty) {
      return WebTableEmpty(
        icon: Icons.search_off_rounded,
        title: context.tr('no_results_title'),
      );
    }
    return ExcludeFocus(
      excluding: _saving,
      child: AbsorbPointer(
        absorbing: _saving,
        child: ListView.builder(
          itemCount: visible.length,
          itemExtent: 34,
          itemBuilder: (context, index) => _buildRow(visible[index]),
        ),
      ),
    );
  }

  Widget _buildRow(Product product) {
    final unit = _examples[product.id]?.inventoryUnit ?? product.unit;
    final error = OutlineInputBorder(
      borderRadius: BorderRadius.circular(WebSheet.controlRadius),
      borderSide: BorderSide(color: WebPalette.danger(context)),
    );
    final invalid = _isInvalid(product);
    return Container(
      key: ValueKey('bring_${product.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: WebPalette.border(context))),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              product.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: webSans(context,
                  fontSize: 12.5, color: WebPalette.ink2(context)),
            ),
          ),
          SizedBox(
            width: _quantityWidth,
            child: Semantics(
              label: product.name,
              child: TextField(
                controller: _controllerOf(product),
                autofocus: product.id == widget.product?.id,
                textAlign: TextAlign.end,
                textInputAction: TextInputAction.next,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
                ],
                onChanged: (_) => setState(() {}),
                style: webMono(context, fontSize: 12),
                decoration: InputDecoration(
                  enabledBorder: invalid ? error : null,
                  focusedBorder: invalid ? error : null,
                  constraints:
                      const BoxConstraints(maxHeight: WebSheet.controlHeight),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: _unitWidth,
            child: Text(
              unit,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: webSans(context,
                  fontSize: 12, color: WebPalette.muted(context)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(List<Product> written, {required bool canSave}) {
    final error = _saveError;
    final notice = error ?? (_slow ? context.tr('web_prod_slow') : null);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: WebPalette.surface2(context),
        border: Border(top: BorderSide(color: WebPalette.border(context))),
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              liveRegion: notice != null,
              child: Text(
                notice ?? '',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: webSans(context,
                    fontSize: 12,
                    color: error == null
                        ? WebPalette.ink(context)
                        : WebPalette.danger(context)),
              ),
            ),
          ),
          const SizedBox(width: 12),
          WebButton(
            label: context.tr(_slow ? 'close' : 'cancel'),
            enabled: !_saving || _slow,
            onPressed: () => _close(hasChanges: written.isNotEmpty),
          ),
          const SizedBox(width: 8),
          if (_loadFailed)
            WebPrimaryButton(
              icon: Icons.refresh_rounded,
              label: context.tr('retry'),
              onPressed: _load,
            )
          else
            WebPrimaryButton(
              icon: Icons.check_rounded,
              label: context.tr('bring_save', {'count': written.length}),
              enabled: canSave && !_saving,
              onPressed: () => _save(written),
            ),
        ],
      ),
    );
  }
}
