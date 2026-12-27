import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mi_despensa_app/models/data_models.dart';
import 'package:mi_despensa_app/models/stock_transfer.dart';
import 'package:mi_despensa_app/providers/app_config_provider.dart';
import 'package:mi_despensa_app/providers/inventory_management_provider.dart';
import 'package:mi_despensa_app/providers/locale_provider.dart';
import 'package:mi_despensa_app/providers/product_catalog_provider.dart';
import 'package:mi_despensa_app/screens/web/web_filters.dart';
import 'package:mi_despensa_app/screens/web/web_inventory_screen.dart';
import 'package:mi_despensa_app/services/demo_seed_service.dart';
import 'package:mi_despensa_app/services/firestore_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'inventory_query_test.dart' show stockItem;
import 'services_and_providers_test.dart'
    show FakeAuthService, FakeFirestoreService;

void main() {
  late FakeFirestoreService firestore;

  Product product(String name, {String? category}) => Product(
        id: 'p_$name',
        name: name,
        unit: 'kg',
        categoryId: category == null ? null : 'cat_hotel',
        categoryName: category,
        isArchived: false,
      );

  setUpAll(initializeDateFormatting);

  setUp(() async {
    SharedPreferences.setMockInitialValues({'app_language': 'es'});
    firestore = FakeFirestoreService();
    firestore.companyVenues['c1'] = const [
      CompanyVenue(id: 'hotel', name: 'Hotel'),
      CompanyVenue(id: 'bar', name: 'Bar'),
    ];
  });

  Future<void> pumpBar(
    WidgetTester tester, {
    UserRole role = UserRole.restaurantManager,
    List<InventoryItem> inBar = const [],
  }) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final id in ['hotel', 'bar']) {
      firestore.restaurants[id] = Restaurant(
        id: id,
        name: id,
        address: 'A',
        companyId: 'c1',
        ownerId: '',
        assignedUsers: const ['u'],
        userRoles: {'u': role.toString()},
      );
    }
    for (final item in [
      product('Tomate', category: 'Verduras'),
      product('Arroz'),
      product('Olla'),
    ]) {
      await firestore.createProduct(item, 'hotel');
    }
    firestore.inventory['hotel'] = {
      'h_olla': stockItem('Olla', type: ItemType.utensil, min: 3, cost: 9),
    };
    firestore.inventory['bar'] = {for (final item in inBar) item.id: item};
    final config = AppConfigProvider(FakeAuthService(), firestore);
    await config.syncAfterAuth(AppUser(
        uid: 'u', role: UserRole.viewer, assignedRestaurants: const ['bar']));
    final inventory = InventoryManagementProvider(firestore)
      ..startWatchingInventory('bar');
    addTearDown(inventory.stopWatchingInventory);
    await inventory.loadLocationsForRestaurant('bar');
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<FirestoreService>.value(value: firestore),
        ChangeNotifierProvider.value(value: config),
        ChangeNotifierProvider.value(value: inventory),
        ChangeNotifierProvider(
            create: (_) => ProductCatalogProvider(firestore)),
        ChangeNotifierProvider(create: (_) => LocaleProvider()),
      ],
      child: const MaterialApp(home: WebInventoryScreen(restaurantId: 'bar')),
    ));
    await tester.pumpAndSettle();
  }

  final open = find.text('Traer productos de la empresa');
  Finder field(String name) => find.descendant(
      of: find.byKey(ValueKey('bring_p_$name')),
      matching: find.byType(TextField));

  testWidgets('agrega solo lo que tiene cantidad, con el producto compartido',
      (tester) async {
    await pumpBar(tester);
    await tester.tap(open);
    await tester.pumpAndSettle();

    await tester.enterText(field('Tomate'), '2,5');
    await tester.enterText(field('Olla'), '4');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agregar 2'));
    await tester.pumpAndSettle();

    final items = {
      for (final item in firestore.inventory['bar']!.values)
        item.productName: item,
    };
    expect(items.keys, unorderedEquals(['Tomate', 'Olla']));
    expect(items['Tomate']!.productId, 'p_Tomate');
    expect(items['Tomate']!.quantity, 2.5);
    // La categoría se crea en este local con el mismo nombre.
    final categories = await firestore.getAllCategories('bar');
    expect(categories.single.name, 'Verduras');
    expect(items['Tomate']!.categoryId, categories.single.id);
    // Tipo del otro local; mínimo y precio no se copian.
    expect(items['Olla']!.itemType, ItemType.utensil);
    expect(items['Olla']!.minimumStockLevel, 0);
    expect(items['Olla']!.averageCostPrice, isNull);
    // El otro local no cambia y el catálogo no se repite.
    expect(firestore.inventory['hotel']!['h_olla']!.quantity, 10);
    expect(await firestore.getAllProducts('bar'), hasLength(3));
    expect(firestore.logs.where((log) => log.eventType == 'ITEM_CREATED'),
        hasLength(2));
    expect(find.text('Se agregaron 2 productos'), findsOneWidget);
  });

  testWidgets('la ubicación elegida vale para todo lo que se carga',
      (tester) async {
    firestore.locations['bar'] = {
      'frio': InventoryLocation(
          id: 'frio', name: 'Cámara de frío', restaurantId: 'bar'),
    };
    await pumpBar(tester);
    await tester.tap(open);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(Dialog), matching: find.byType(WebFilterMenu)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cámara de frío').last);
    await tester.pumpAndSettle();
    await tester.enterText(field('Arroz'), '1');
    await tester.enterText(field('Tomate'), '2');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agregar 2'));
    await tester.pumpAndSettle();
    expect(firestore.inventory['bar']!.values.map((item) => item.locationId),
        ['frio', 'frio']);
  });

  testWidgets('no ofrece lo que ya está y el buscador no borra lo escrito',
      (tester) async {
    await pumpBar(tester, inBar: [stockItem('Arroz')]);
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(field('Arroz'), findsNothing);

    await tester.enterText(field('Tomate'), '7');
    await tester.enterText(
        find
            .descendant(
                of: find.byType(Dialog), matching: find.byType(TextField))
            .first,
        'olla');
    await tester.pumpAndSettle();
    expect(field('Tomate'), findsNothing);
    expect(find.text('Agregar 1'), findsOneWidget);
  });

  testWidgets('una cantidad mal escrita no se puede guardar', (tester) async {
    await pumpBar(tester);
    await tester.tap(open);
    await tester.pumpAndSettle();
    await tester.enterText(field('Tomate'), '1,2,3');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agregar 1'));
    await tester.pumpAndSettle();
    expect(firestore.inventory['bar'], isEmpty);
  });

  testWidgets('si se corta, quedan escritos los que faltan', (tester) async {
    await pumpBar(tester);
    await tester.tap(open);
    await tester.pumpAndSettle();
    await tester.enterText(field('Arroz'), '1');
    await tester.enterText(field('Olla'), '2');
    await tester.pumpAndSettle();
    firestore.createItemsLeft = 1;
    await tester.tap(find.text('Agregar 2'));
    await tester.pumpAndSettle();
    expect(find.textContaining('sin conexión'), findsOneWidget);

    firestore.createItemsLeft = null;
    await tester.tap(find.text('Agregar 1'));
    await tester.pumpAndSettle();
    expect(firestore.inventory['bar']!.values.map((item) => item.productName),
        unorderedEquals(['Arroz', 'Olla']));
  });

  testWidgets('si no carga, avisa y se puede reintentar', (tester) async {
    await pumpBar(tester);
    firestore.companyStockError = Exception('sin permiso');
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.text('No se pudieron cargar los productos de la empresa'),
        findsOneWidget);
    firestore.companyStockError = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(field('Tomate'), findsOneWidget);
  });

  Finder unloaded(String name) => find.byKey(ValueKey('unloaded_p_$name'));

  testWidgets('un local nuevo muestra los productos de la empresa en cero',
      (tester) async {
    await pumpBar(tester);
    for (final name in ['Arroz', 'Olla', 'Tomate']) {
      expect(unloaded(name), findsOneWidget);
    }
    expect(find.text('SIN CARGAR'), findsNWidgets(3));
    expect(find.text('0 kg'), findsNWidgets(3));
    // Ver no escribe nada, y no son agotados.
    expect(firestore.inventory['bar'], isEmpty);
    await tester.tap(find.text('AGOTADOS'));
    await tester.pumpAndSettle();
    expect(find.text('SIN CARGAR'), findsNothing);
  });

  testWidgets('lo que crea otro local aparece solo', (tester) async {
    await pumpBar(tester, inBar: [stockItem('Arroz')]);
    expect(unloaded('Arroz'), findsNothing);
    await firestore.createProduct(product('Vino'), 'hotel');
    await tester.pumpAndSettle();
    expect(unloaded('Vino'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'vino');
    await tester.pumpAndSettle();
    expect(unloaded('Vino'), findsOneWidget);
    expect(unloaded('Tomate'), findsNothing);
  });

  testWidgets('al tocar uno se escribe cuánto hay y queda cargado',
      (tester) async {
    await pumpBar(tester);
    await tester.tap(unloaded('Tomate'));
    await tester.pumpAndSettle();
    expect(field('Arroz'), findsNothing);
    expect(
        tester
            .widget<EditableText>(find.descendant(
                of: field('Tomate'), matching: find.byType(EditableText)))
            .focusNode
            .hasFocus,
        isTrue);
    await tester.enterText(field('Tomate'), '3');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agregar 1'));
    await tester.pumpAndSettle();
    expect(firestore.inventory['bar']!.values.single.quantity, 3);
    expect(unloaded('Tomate'), findsNothing);
    expect(unloaded('Arroz'), findsOneWidget);
  });

  test('los ejemplos se comparten y no se repiten en otro local', () async {
    for (final id in ['hotel', 'bar']) {
      firestore.restaurants[id] = Restaurant(
        id: id,
        name: id,
        address: 'A',
        companyId: 'c1',
        ownerId: '',
        assignedUsers: const ['u'],
        userRoles: const {},
      );
      await DemoSeedService.populateDemoData(
        restaurantId: id,
        user: null,
        firestore: firestore,
        inventory: InventoryManagementProvider(firestore),
        catalog: ProductCatalogProvider(firestore),
      );
    }
    Set<String> ids(String venue) => {
          for (final item in firestore.inventory[venue]!.values) item.productId,
        };
    expect(ids('bar'), ids('hotel'));
    expect({for (final p in await firestore.getAllProducts('bar')) p.id},
        ids('hotel'));
  });

  Finder menuOf(String name) => find.descendant(
      of: unloaded(name), matching: find.byIcon(Icons.more_horiz_rounded));

  Future<void> remove(WidgetTester tester, String name) async {
    await tester.tap(menuOf(name));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quitar de toda la empresa'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar'));
    await tester.pumpAndSettle();
  }

  testWidgets('el ADMIN quita de la empresa lo que nadie tiene cargado',
      (tester) async {
    firestore.companies['c1'] = Company(id: 'c1', name: 'Grupo', admins: [
      AppUser(uid: 'u', role: UserRole.viewer, assignedRestaurants: const []),
    ]);
    await pumpBar(tester);

    await remove(tester, 'Tomate');
    expect(unloaded('Tomate'), findsNothing);
    expect(firestore.products['c1']!['p_Tomate']!.isArchived, isTrue);

    // El hotel tiene ollas: no se toca.
    await remove(tester, 'Olla');
    expect(unloaded('Olla'), findsOneWidget);
    expect(firestore.products['c1']!['p_Olla']!.isArchived, isFalse);
    expect(firestore.inventory['hotel'], hasLength(1));
  });

  testWidgets('un gerente no puede quitar de la empresa', (tester) async {
    await pumpBar(tester);
    expect(menuOf('Tomate'), findsNothing);
  });

  testWidgets('el empleado los ve pero no los carga', (tester) async {
    await pumpBar(tester, role: UserRole.employee);
    await tester.tap(unloaded('Tomate'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(open, findsNothing);
  });
}
