/*
 * Copyright (C) 2017, David PHAM-VAN <dev.nfet.net@gmail.com>
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import 'dart:io';
import 'dart:math' as math;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart';
import 'package:test/test.dart';

import 'utils.dart';

late Document pdf;

List<TableRow> buildTable({
  required Context? context,
  int count = 10,
  bool repeatHeader = false,
}) {
  final rows = <TableRow>[];
  {
    final tableRow = <Widget>[];
    for (final cell in <String>['Hue', 'Color', 'RGBA']) {
      tableRow.add(
        Container(
          alignment: Alignment.center,
          margin: const EdgeInsets.all(5),
          child: Text(cell, style: Theme.of(context!).tableHeader),
        ),
      );
    }
    rows.add(TableRow(children: tableRow, repeat: repeatHeader));
  }

  for (var y = 0; y < count; y++) {
    final h = math.sin(y / count) * 365;
    final PdfColor color = PdfColorHsv(h, 1.0, 1.0);
    final tableRow = <Widget>[
      Container(
        margin: const EdgeInsets.all(5),
        child: Text('${h.toInt()}°', style: Theme.of(context!).tableCell),
      ),
      Container(
        margin: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: color,
          borderRadius: const BorderRadius.all(Radius.circular(5)),
        ),
        height: Theme.of(context).tableCell.fontSize,
      ),
      Container(
        margin: const EdgeInsets.all(5),
        child: Text(color.toHex(), style: Theme.of(context).tableCell),
      ),
    ];
    rows.add(TableRow(children: tableRow));
  }

  return rows;
}

void main() {
  setUpAll(() {
    Document.debug = true;
    RichText.debug = true;
    pdf = Document();
  });

  test('Table Widget empty', () {
    pdf.addPage(Page(build: (Context context) => Table()));
  });

  test('Table Widget filled', () {
    pdf.addPage(
      Page(
        build: (Context context) => Table(
          children: buildTable(context: context, count: 20),
          border: TableBorder.all(),
          tableWidth: TableWidth.max,
        ),
      ),
    );
  });

  test('Table Widget multi-pages', () {
    pdf.addPage(
      MultiPage(
        build: (Context context) => <Widget>[
          Table(
            children: buildTable(context: context, count: 200),
            border: TableBorder.all(),
            tableWidth: TableWidth.max,
          ),
        ],
      ),
    );
  });

  test('Table Widget multi-pages with header', () {
    pdf.addPage(
      MultiPage(
        build: (Context context) => <Widget>[
          Table(
            children: buildTable(
              context: context,
              count: 200,
              repeatHeader: true,
            ),
            border: TableBorder.all(),
            tableWidth: TableWidth.max,
          ),
        ],
      ),
    );
  });

  test('Table Widget multi-pages short', () {
    pdf.addPage(
      MultiPage(
        build: (Context context) => <Widget>[
          SizedBox(height: 710),
          Table(
            children: buildTable(context: context, count: 4),
            border: TableBorder.all(),
            tableWidth: TableWidth.max,
          ),
        ],
      ),
    );
  });

  test('Table Widget multi-pages short header', () {
    pdf.addPage(
      MultiPage(
        build: (Context context) => <Widget>[
          SizedBox(height: 710),
          Table(
            children: buildTable(
              context: context,
              count: 4,
              repeatHeader: true,
            ),
            border: TableBorder.all(),
            tableWidth: TableWidth.max,
          ),
        ],
      ),
    );
  });

  test('Table Widget Widths', () {
    pdf.addPage(
      Page(
        build: (Context context) => Table(
          children: buildTable(context: context, count: 20),
          border: TableBorder.all(),
          columnWidths: <int, TableColumnWidth>{
            0: const FixedColumnWidth(80),
            1: const FlexColumnWidth(2),
            2: const FractionColumnWidth(.2),
          },
        ),
      ),
    );
  });

  test('Table Widget TableCellVerticalAlignment', () {
    pdf.addPage(
      MultiPage(
        build: (Context context) {
          return <Widget>[
            Table(
              defaultColumnWidth: const FixedColumnWidth(20),
              children: List<TableRow>.generate(
                TableCellVerticalAlignment.values.length,
                (int index) {
                  final align = TableCellVerticalAlignment
                      .values[index % TableCellVerticalAlignment.values.length];

                  return TableRow(
                    verticalAlignment: align,
                    children: <Widget>[
                      Container(child: Text('Vertical'), color: PdfColors.red),
                      Container(
                        child: Text('alignment $index'),
                        color: PdfColors.yellow,
                        height: 60,
                      ),
                      Container(
                        child: Text(align.toString().substring(27)),
                        color: PdfColors.green,
                      ),
                    ],
                  );
                },
              ),
            ),
          ];
        },
      ),
    );
  });

  test('Table fromTextArray', () {
    pdf.addPage(
      Page(
        build: (Context context) => TableHelper.fromTextArray(
          context: context,
          tableWidth: TableWidth.min,
          data: <List<dynamic>>[
            <dynamic>['One', 'Two', 'Three'],
            <dynamic>[1, 2, 3],
            <dynamic>[4, 5, 6],
          ],
        ),
      ),
    );
  });

  test('Table fromTextArray with formatting', () {
    pdf.addPage(
      Page(
        build: (Context context) => TableHelper.fromTextArray(
          border: null,
          cellAlignment: Alignment.center,
          headerDecoration: const BoxDecoration(
            borderRadius: BorderRadius.all(Radius.circular(2)),
            color: PdfColors.indigo,
          ),
          headerHeight: 25,
          cellHeight: 40,
          headerStyle: TextStyle(
            color: PdfColors.white,
            fontWeight: FontWeight.bold,
          ),
          rowDecoration: const BoxDecoration(
            border: Border(
              bottom: BorderSide(color: PdfColors.indigo, width: .5),
            ),
          ),
          headers: <dynamic>['One', 'Two', 'Three'],
          data: <List<dynamic>>[
            <dynamic>[1, 2, 3],
            <dynamic>[4, 5, 6],
            <dynamic>[7, 8, 9],
          ],
        ),
      ),
    );
  });

  test('Table fromTextArray with directionality', () {
    pdf.addPage(
      Page(
        theme: ThemeData.withFont(base: loadFont('hacen-tunisia.ttf')),
        build: (Context context) => Directionality(
          textDirection: TextDirection.rtl,
          child: TableHelper.fromTextArray(
            headers: <dynamic>['ثلاثة', 'اثنان', 'واحد'],
            cellAlignment: Alignment.centerRight,
            data: <List<dynamic>>[
              <dynamic>['الكلب', 'قط', 'ذئب'],
              <dynamic>['فأر', 'بقرة', 'طائر'],
            ],
          ),
        ),
      ),
    );
  });

  test('Table fromTextArray with alignment', () {
    pdf.addPage(
      Page(
        build: (Context context) => TableHelper.fromTextArray(
          cellAlignment: Alignment.center,
          data: <List<String>>[
            <String>['line 1', 'Text\n\n\ntext'],
            <String>['line 2', 'Text\n\n\ntext'],
            <String>['line 3', 'Text\n\n\ntext'],
          ],
        ),
      ),
    );
  });

  test('Table Widget Span', () {
    Widget _buildSpanCell({
      int columnSpan = 1,
      int rowSpan = 1,
      PdfColor? color,
      double? height,
    }) {
      return TableCell(
        child: Container(
          color: color,
          height: height,
          child: Text(
            'colSpan: $columnSpan, rowSpan: $rowSpan, height: $height',
          ),
        ),
        columnSpan: columnSpan,
        rowSpan: rowSpan,
      );
    }

    pdf.addPage(
      Page(
        build: (Context context) => Table(
          children: [
            TableRow(
              verticalAlignment: TableCellVerticalAlignment.middle,
              children: [
                Container(color: PdfColors.blue, height: 20),
                Container(color: PdfColors.red, height: 20),
                Container(color: PdfColors.green, height: 30),
              ],
            ),
            TableRow(
              children: [
                _buildSpanCell(columnSpan: 2, color: PdfColors.red, height: 20),
                Container(color: PdfColors.blue, height: 20),
              ],
            ),
            TableRow(
              children: [
                Container(color: PdfColors.green, height: 20),
                _buildSpanCell(
                  columnSpan: 2,
                  color: PdfColors.blue,
                  height: 20,
                ),
              ],
            ),
            TableRow(
              children: [
                _buildSpanCell(
                  columnSpan: 3,
                  color: PdfColors.blue,
                  height: 20,
                ),
              ],
            ),
            TableRow(
              verticalAlignment: TableCellVerticalAlignment.bottom,
              children: [
                Container(color: PdfColors.red, height: 20),
                _buildSpanCell(
                  columnSpan: 2,
                  rowSpan: 2,
                  color: PdfColors.green,
                  height: 60,
                ),
              ],
            ),
            TableRow(
              children: [
                _buildSpanCell(rowSpan: 2, color: PdfColors.green, height: 60),
              ],
            ),
            TableRow(
              verticalAlignment: TableCellVerticalAlignment.full,
              children: [
                Container(color: PdfColors.blue, height: 20),
                _buildSpanCell(rowSpan: 2, color: PdfColors.red),
              ],
            ),
            TableRow(
              children: [
                Container(color: PdfColors.red, height: 20),
                Container(color: PdfColors.green, height: 20),
              ],
            ),
            TableRow(
              verticalAlignment: TableCellVerticalAlignment.full,
              children: [
                _buildSpanCell(rowSpan: 2, color: PdfColors.blue),
                _buildSpanCell(rowSpan: 2, color: PdfColors.red),
                Container(color: PdfColors.green),
              ],
            ),
            TableRow(
              verticalAlignment: TableCellVerticalAlignment.full,
              children: [Container(color: PdfColors.blue)],
            ),
          ],
          border: TableBorder.all(),
          columnWidths: <int, TableColumnWidth>{
            0: const FixedColumnWidth(80),
            1: const FlexColumnWidth(2),
            2: const FractionColumnWidth(.2),
          },
        ),
      ),
    );
  });

  test('Table Widget Span across page break', () {
    // A cell spanning more rows than fit on one page (#1957).
    for (final spanContentHeight in [10.0, 900.0]) {
      final spanCell = TableCell(
        rowSpan: 60,
        child: Container(
          color: PdfColors.amber,
          height: spanContentHeight,
          child: Text('rowSpan: 60, height: $spanContentHeight'),
        ),
      );
      pdf.addPage(
        MultiPage(
          build: (Context context) => [
            Table(
              border: TableBorder.all(),
              columnWidths: const <int, TableColumnWidth>{
                0: FixedColumnWidth(150),
                1: FixedColumnWidth(100),
              },
              children: [
                TableRow(children: [spanCell, Text('Row 0')]),
                for (var i = 1; i < 60; i++)
                  TableRow(children: [Text('Row $i')]),
              ],
            ),
          ],
        ),
      );
    }
  });

  test('Table Widget TableCell verticalAlignment', () {
    TableCell cell(TableCellVerticalAlignment? alignment) => TableCell(
      verticalAlignment: alignment,
      child: Container(color: PdfColors.blue, height: 20),
    );

    final top = cell(TableCellVerticalAlignment.top);
    final middle = cell(TableCellVerticalAlignment.middle);
    final bottom = cell(TableCellVerticalAlignment.bottom);
    final full = cell(TableCellVerticalAlignment.full);
    final inherited = cell(null);

    final document = Document();
    document.addPage(
      Page(
        build: (Context context) => Table(
          defaultVerticalAlignment: TableCellVerticalAlignment.top,
          defaultColumnWidth: const FixedColumnWidth(50),
          children: [
            TableRow(
              verticalAlignment: TableCellVerticalAlignment.bottom,
              children: [
                Container(color: PdfColors.red, height: 60),
                top,
                middle,
                bottom,
                full,
                inherited,
              ],
            ),
          ],
        ),
      ),
    );
    return document.save().then((_) {
      // Table coordinates: the row spans from 0 (bottom) to 60 (top).
      expect(top.box!.top, 60);
      expect(middle.box!.bottom, 20);
      expect(bottom.box!.bottom, 0);
      expect(full.box!.height, 60);
      expect(full.box!.bottom, 0);
      // Falls back to the row alignment, not the table default.
      expect(inherited.box!.bottom, 0);
    });
  });

  test('Table Widget full alignment of a spanned cell', () async {
    // A spans rows 0-1 with `full` alignment, B spans rows 1-2 and grows
    // row 1 after A's row was laid out: A must still fill both rows.
    final a = TableCell(
      rowSpan: 2,
      verticalAlignment: TableCellVerticalAlignment.full,
      child: Container(color: PdfColors.red200),
    );
    final b = TableCell(
      rowSpan: 2,
      child: Container(color: PdfColors.blue200, height: 100),
    );
    Widget cell() => Container(color: PdfColors.grey300, height: 20);

    final document = Document();
    document.addPage(
      Page(
        build: (Context context) => Table(
          defaultColumnWidth: const FixedColumnWidth(50),
          children: [
            TableRow(children: [a, cell(), cell()]),
            TableRow(children: [b, cell()]),
            TableRow(children: [cell(), cell()]),
          ],
        ),
      ),
    );
    await document.save();

    // Rows 0 and 1 are 20pt each, B adds (100 - 40) / 2 = 30pt to rows 1 and 2.
    expect(a.box!.height, 70);
    // A starts at the top of the 120pt high table.
    expect(a.box!.top, 120);
  });

  tearDownAll(() async {
    final file = File('widgets-table.pdf');
    await file.writeAsBytes(await pdf.save());
  });
}
