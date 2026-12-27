import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mi_despensa_app/screens/web/web_column_fit.dart';
import 'package:mi_despensa_app/screens/web/web_data_table.dart';
import 'package:mi_despensa_app/screens/web/web_sheet.dart';

void main() {
  double total(List<double> widths) => widths.reduce((a, b) => a + b);

  group('reparto del ancho', () {
    test('si entra todo, cada columna mide lo suyo', () {
      expect(
        WebColumnFit.distribute(
            [(width: 120, shrinks: true), (width: 80, shrinks: false)], 1000),
        [120, 80],
      );
    });

    test('si falta lugar, se achican solo los textos más anchos', () {
      expect(
        WebColumnFit.distribute([
          (width: 400, shrinks: true),
          (width: 110, shrinks: true),
          (width: 100, shrinks: false),
        ], 500),
        [290, 110, 100],
      );
    });

    test('en una ventana mínima nada se sale', () {
      final widths = WebColumnFit.distribute([
        (width: 400, shrinks: true),
        (width: 300, shrinks: true),
        (width: 300, shrinks: false),
      ], 300);
      expect(total(widths), closeTo(300, 0.01));
    });
  });

  Future<void> pumpTable(WidgetTester tester, List<String> rows,
      {double width = 1200}) async {
    tester.view.physicalSize = Size(width, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: WebDataTable<String>(
        rows: rows,
        idOf: (row) => row,
        columns: [
          WebColumn(
            label: 'A',
            flex: 5,
            sortKey: (row) => row,
            cell: (_, row) => WebCellText(row, strong: true),
          ),
          WebColumn(label: 'B', width: 300, cell: (_, __) => const Text('x')),
        ],
      ),
    ));
  }

  double columnWidth(WidgetTester tester, String text) => tester
      .getSize(find.ancestor(
          of: find.text(text), matching: find.byType(WebSheetCell)))
      .width;

  testWidgets('la columna sigue al texto más largo y no lo corta',
      (tester) async {
    await pumpTable(tester, ['Sal', 'Pan']);
    final short = columnWidth(tester, 'Sal');
    await pumpTable(tester, ['Sal', 'Aceite de oliva']);
    final long = columnWidth(tester, 'Sal');

    expect(long, greaterThan(short));
    expect(long, lessThan(400));
    expect(
        tester.renderObject<RenderBox>(find.text('Aceite de oliva')).size.width,
        lessThan(long - WebSheetCell.textPadding.horizontal));
    expect(columnWidth(tester, 'A'), long);
  });

  testWidgets('ordenar no mueve las columnas', (tester) async {
    await pumpTable(tester, ['Sal', 'Aceite de oliva']);
    final before = columnWidth(tester, 'Sal');
    await tester.tap(find.text('A'));
    await tester.pumpAndSettle();
    expect(columnWidth(tester, 'Sal'), before);
  });

  testWidgets('un nombre larguísimo se corta sin desbordar', (tester) async {
    await pumpTable(tester, ['Sal', 'Aceite ' * 40], width: 500);
    expect(tester.takeException(), isNull);
    expect(columnWidth(tester, 'Sal'), lessThanOrEqualTo(200));
  });
}
