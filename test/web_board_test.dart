import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mi_despensa_app/models/data_models.dart';
import 'package:mi_despensa_app/models/stock_transfer.dart';
import 'package:mi_despensa_app/models/supplier_order.dart';
import 'package:mi_despensa_app/providers/app_config_provider.dart';
import 'package:mi_despensa_app/providers/inventory_management_provider.dart';
import 'package:mi_despensa_app/providers/locale_provider.dart';
import 'package:mi_despensa_app/screens/web/web_board.dart';
import 'package:mi_despensa_app/screens/web/web_board_ticker.dart';
import 'package:mi_despensa_app/services/firestore_service.dart';
import 'package:mi_despensa_app/services/news_service.dart';
import 'package:mi_despensa_app/utils/board.dart';
import 'package:mi_despensa_app/utils/inventory_query.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'inventory_query_test.dart' show stockItem;
import 'services_and_providers_test.dart'
    show FakeAuthService, FakeFirestoreService;

final now = DateTime(2026, 12, 26, 12);

ActivityLogEntry entry(
  String type,
  Map<String, dynamic> details, {
  int hour = 9,
  int day = 26,
  String email = 'ana@x.com',
  String user = 'ana',
}) =>
    ActivityLogEntry(
      id: '$type$day$hour$details',
      timestamp: Timestamp.fromDate(DateTime(2026, 12, day, hour)),
      eventType: type,
      details: details,
      userId: user,
      userEmail: email,
      restaurantId: 'hotel',
    );

Map<String, dynamic> plates(num diff, [Map<String, dynamic> more = const {}]) =>
    {
      'productId': 'p_Plato',
      'productName': 'Plato',
      'unit': 'u',
      'diff': diff,
      ...more,
    };

StockTransfer transfer({
  String from = 'hotel',
  String to = 'bar',
  double? received,
  String? returnOf,
}) =>
    StockTransfer(
      id: '$from$to$received',
      fromVenueId: from,
      fromVenueName: from == 'hotel' ? 'Hotel' : 'Bar',
      toVenueId: to,
      toVenueName: to == 'hotel' ? 'Hotel' : 'Bar',
      itemId: 'Plato',
      productId: 'p_Plato',
      productName: 'Plato',
      unit: 'u',
      quantity: 4,
      returnOf: returnOf,
      status: received == null ? TransferStatus.sent : TransferStatus.received,
      receivedQuantity: received,
      sentBy: 'leo',
      sentByName: 'Leo',
      sentAt: Timestamp.fromDate(now),
      closedAt: received == null ? null : Timestamp.fromDate(now),
    );

SupplierOrder order(String supplier, {DateTime? due}) => SupplierOrder(
      id: supplier,
      number: 7,
      supplierName: supplier,
      lines: const [],
      createdAt: Timestamp.fromDate(now),
      createdBy: 'leo',
      createdByName: 'Leo',
      expectedAt: due == null ? null : Timestamp.fromDate(due),
    );

void main() {
  group('Board', () {
    List<String> diary(List<ActivityLogEntry> logs, {String lang = 'es'}) => [
          for (final line in Board.of(
            venueId: 'hotel',
            lang: lang,
            now: now,
            logs: logs,
            names: const {'leo': 'Leo Paz'},
          ).diary)
            '${line.who} ${line.text}',
        ];

    test('lo urgente: vencidos, por vencer y agotados, en ese orden', () {
      final board = Board.of(
        venueId: 'hotel',
        lang: 'es',
        now: now,
        items: [
          stockItem('Salmón', expiry: DateTime(2026, 12, 27)),
          stockItem('Yogur', expiry: DateTime(2026, 12, 24)),
          stockItem('Pan', expiry: DateTime(2026, 12, 26)),
          stockItem('Arroz', expiry: DateTime(2027, 6)),
          stockItem('Leche', qty: 0, expiry: DateTime(2026, 12, 20)),
          stockItem('Café', is86: true),
        ],
      );
      expect(board.urgent.map((line) => line.text), [
        'Yogur: venció hace 2 días',
        'Pan: vence hoy',
        'Salmón: vence mañana',
        '2 agotados',
      ]);
      expect(board.urgent.first.item?.id, 'Yogur');
      expect(board.urgent.last.query?.stock, StockFilter.out);
      expect(board.urgent.last.detail, 'Leche, Café');
    });

    test('un faltante avisa en el origen, y lo que viene, en el destino', () {
      Board seenBy(String venue, StockTransfer transfer) =>
          Board.of(venueId: venue, lang: 'es', now: now, transfers: [transfer]);

      final short = transfer(received: 3);
      expect(seenBy('hotel', short).urgent.single.text,
          'Faltó en el envío a Bar: Plato (1 u)');
      expect(seenBy('bar', short).isEmpty, isTrue);
      expect(seenBy('bar', transfer()).todo.single.text,
          'Por recibir de Hotel: Plato (4 u)');
      expect(seenBy('hotel', transfer()).isEmpty, isTrue);
      expect(
          seenBy('hotel', transfer(from: 'bar', to: 'hotel', returnOf: 'x'))
              .todo
              .single
              .text,
          'Vuelve de Bar: Plato (4 u)');
    });

    test('solo los pedidos de hoy o atrasados, y los equipos en reparación',
        () {
      final board = Board.of(
        venueId: 'hotel',
        lang: 'es',
        now: now,
        orders: [
          order('Meier', due: DateTime(2026, 12, 26)),
          order('', due: DateTime(2026, 12, 25)),
          order('Mañana', due: DateTime(2026, 12, 27)),
          order('Sin fecha'),
        ],
        items: [
          stockItem('Horno', equipment: EquipmentStatus.maintenance),
        ],
      );
      expect(board.todo.map((line) => line.text), [
        'Pedido de Meier: llega hoy',
        'Pedido de #7: atrasado',
        'En reparación: Horno',
      ]);
    });

    test('junta lo que una persona repitió y deja afuera lo de ayer', () {
      expect(
        diary([
          entry('AREA_WITHDRAWAL', plates(-1, {'area': 'Cocina'}), hour: 8),
          entry('AREA_WITHDRAWAL', plates(-3, {'area': 'Cocina'}), hour: 9),
          entry('AREA_WITHDRAWAL', plates(-2, {'area': 'Bar'}), hour: 10),
          entry('AREA_WITHDRAWAL', plates(-9, {'area': 'Cocina'}), day: 25),
          entry('STOCK_TAKE', {'productId': 'a', 'productName': 'A'}, hour: 7),
          entry('STOCK_TAKE', {'productId': 'b', 'productName': 'B'}, hour: 7),
          entry('CATEGORY_CREATED', {}, hour: 11),
        ]),
        [
          'Ana retiró Plato (2 u) para Bar',
          'Ana retiró Plato (4 u) para Cocina',
          'Ana contó 2 productos',
        ],
      );
    });

    test('lo que se recibe y se devuelve de un envío se dice aparte', () {
      Map<String, dynamic> from(num diff, num returned) =>
          plates(diff, {'venue': 'Hotel', 'returned': returned});
      expect(
        diary([
          entry('TRANSFER_RECEIVED', from(3, 1), user: 'leo'),
          entry('TRANSFER_RECEIVED', from(0, 4), hour: 8),
        ]),
        [
          'Leo Paz recibió de Hotel: Plato (3 u)',
          'Leo Paz devolvió a Hotel: Plato (1 u)',
          'Ana devolvió a Hotel: Plato (4 u)',
        ],
      );
    });

    test('nunca muestra precios, y no queda texto sin traducir', () {
      const types = [
        'AREA_WITHDRAWAL',
        'STOCK_CHANGE',
        'STOCK_TAKE',
        'WASTE_OR_BREAKAGE',
        'ITEM_CREATED',
        'ITEM_EDITED',
        'ITEM_DELETED',
        'TRANSFER_SENT',
        'TRANSFER_RECEIVED',
        'TRANSFER_CANCELLED',
        'EQUIPMENT_TRANSFER',
        'MAINTENANCE_REPORTED',
        'CLEANING_DONE',
      ];
      for (final lang in ['es', 'en', 'de', 'it', 'fr']) {
        final lines = diary(lang: lang, [
          for (final type in types)
            entry(type, plates(2, {'purchasePrice': 987, 'unitCost': 987})),
          entry('STOCK_CHANGE',
              plates(2, {'source': 'PURCHASE_RECEIPT', 'purchasePrice': 987})),
        ]);
        expect(lines, hasLength(types.length + 1));
        for (final line in lines) {
          expect(line, isNot(contains('987')));
          expect(line, isNot(anyOf(contains('board_'), contains('{'))));
          expect(line, contains('Plato'));
        }
      }
    });

    test('si hubo más movimientos de los que se leen, la cuenta es un mínimo',
        () {
      expect(
        diary([
          for (var i = 0; i < Board.maxLogs; i++)
            entry('ITEM_CREATED', {'productId': '$i', 'productName': '$i'}),
        ]),
        ['Ana agregó 100+ productos'],
      );
    });
  });

  test('las noticias solo llevan enlaces https', () {
    final news = parseNews('{"ok":true,"items":['
        '{"title":"A","url":"https://a.ch/1","source":"Uno"},'
        '{"title":"B","url":"javascript:alert(1)","source":""},'
        '{"title":"","url":"https://a.ch"},"x"]}');
    expect(news.map((line) => (line.who, line.text, line.url)),
        [('Uno', 'A', 'https://a.ch/1'), (null, 'B', null)]);
    expect(parseNews('[]'), isEmpty);
  });

  group('WebBoard', () {
    late FakeFirestoreService firestore;
    late InventoryManagementProvider inventory;
    final opened = <BoardLine>[];
    var hidden = false;

    setUp(() async {
      SharedPreferences.setMockInitialValues({'app_language': 'es'});
      await initializeDateFormatting();
      firestore = FakeFirestoreService();
      opened.clear();
      hidden = false;
    });

    Future<void> pumpBoard(
      WidgetTester tester, {
      List<BoardLine> news = const [],
      Map<String, String> byLang = const {},
      double width = 1300,
      bool reduced = false,
    }) async {
      tester.view.physicalSize = Size(width, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      inventory = InventoryManagementProvider(firestore);
      await inventory.loadInventoryItems('hotel');
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider(
              create: (_) => AppConfigProvider(FakeAuthService(), firestore)),
          ChangeNotifierProvider.value(value: inventory),
          ChangeNotifierProvider(create: (_) => LocaleProvider()),
          Provider<FirestoreService>.value(value: firestore),
        ],
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
                size: Size(width, 700), disableAnimations: reduced),
            child: Scaffold(
              body: Column(children: [
                WebBoard(
                  restaurantId: 'hotel',
                  onOpen: opened.add,
                  onHide: () => hidden = true,
                  loadNews: (lang) async => [
                    ...news,
                    if (byLang[lang] case final text?)
                      BoardLine(text, tone: BoardTone.news),
                  ],
                  now: () => now,
                ),
              ]),
            ),
          ),
        ),
      ));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    void stock(List<InventoryItem> items) => firestore.inventory['hotel'] = {
          for (final item in items) item.id: item,
        };

    testWidgets('sin nada que decir no ocupa lugar', (tester) async {
      await pumpBoard(tester);
      expect(find.text('Pizarrón'), findsNothing);
      expect(tester.getSize(find.byType(WebBoard)).height, 0);
    });

    testWidgets('se abre, y al tocar un aviso va al producto', (tester) async {
      stock([
        stockItem('Yogur', expiry: DateTime(2026, 12, 25)),
        stockItem('Leche', qty: 0),
      ]);
      firestore.logs.add(
          entry('AREA_WITHDRAWAL', plates(-4, {'area': 'Cocina'}), hour: 9));
      await pumpBoard(tester);
      expect(find.text('Agotado: Leche'), findsOneWidget);
      expect(find.textContaining('retiró Plato (4 u) para Cocina'),
          findsNWidgets(2));

      await tester.tap(find.text('Yogur: venció ayer'));
      expect(opened.single.item?.id, 'Yogur');

      await tester.tap(find.text('Pizarrón'));
      await tester.pump();
      expect(find.text('DIARIO DE HOY'), findsOneWidget);
      expect(find.text('Nada por ahora'), findsNWidgets(2));

      await tester.tap(find.byTooltip('Ocultar el pizarrón'));
      expect(hidden, isTrue);
    });

    testWidgets('se mueve, se pausa y se frena con el mouse', (tester) async {
      await pumpBoard(tester, news: const [
        BoardLine('Titular',
            who: 'Medio', tone: BoardTone.news, url: 'https://a.ch'),
      ]);
      double x() => tester.getTopLeft(find.textContaining('Titular').first).dx;
      Future<bool> moves() async {
        final before = x();
        await tester.pump(const Duration(seconds: 1));
        return x() != before;
      }

      expect(await moves(), isTrue);
      await tester.tap(find.byTooltip('Pausar'));
      await tester.pump();
      expect(await moves(), isFalse);
      await tester.tap(find.byTooltip('Seguir'));
      await tester.pump();
      expect(await moves(), isTrue);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(
          location: tester.getCenter(find.byType(WebBoardTicker)));
      addTearDown(mouse.removePointer);
      await tester.pump();
      expect(await moves(), isFalse);
    });

    testWidgets('al cambiar de idioma cambian las noticias', (tester) async {
      await pumpBoard(tester, byLang: const {'es': 'Cocina', 'de': 'Küche'});
      expect(find.text('Cocina'), findsNWidgets(2));
      await tester
          .element(find.byType(WebBoard))
          .read<LocaleProvider>()
          .setLanguage('de');
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Cocina'), findsNothing);
      expect(find.text('Küche'), findsNWidgets(2));
    });

    testWidgets('lo nuevo entra en la vuelta siguiente', (tester) async {
      stock([stockItem('Horno', equipment: EquipmentStatus.maintenance)]);
      await pumpBoard(tester);
      stock([
        stockItem('Horno', equipment: EquipmentStatus.maintenance),
        stockItem('Batidora', equipment: EquipmentStatus.maintenance),
      ]);
      await inventory.loadInventoryItems('hotel');
      await tester.pump();
      expect(find.text('En reparación: Batidora'), findsNothing);
      await tester.pump(const Duration(minutes: 1));
      await tester.pump();
      expect(find.text('En reparación: Batidora'), findsNWidgets(2));
    });

    testWidgets('con menos animaciones queda quieto; angosto no se desborda',
        (tester) async {
      stock([
        for (var i = 0; i < 12; i++)
          stockItem('Producto con un nombre bastante largo $i',
              expiry: DateTime(2026, 12, 27)),
      ]);
      await pumpBoard(tester,
          width: 520,
          reduced: true,
          news: const [BoardLine('Titular', tone: BoardTone.news)]);
      expect(find.byTooltip('Pausar'), findsNothing);
      expect(find.text('y 11 más'), findsOneWidget);
      await tester.tap(find.text('y 11 más'));
      await tester.pump();
      expect(find.text('y 4 más'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
