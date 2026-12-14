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

import 'dart:convert';

import 'package:pdf/pdf.dart';
import 'package:test/test.dart';

Future<String> _content(void Function(PdfDocument, PdfGraphics) draw) async {
  final pdf = PdfDocument(compress: false);
  final page = PdfPage(pdf, pageFormat: PdfPageFormat.a4);
  draw(pdf, page.getGraphics());
  return latin1.decode(await pdf.save());
}

void main() {
  test(
    'Pdf text spans share one text object with their own font and rise',
    () async {
      final content = await _content((pdf, canvas) {
        final regular = PdfFont.helvetica(pdf);
        final bold = PdfFont.helveticaBold(pdf);
        canvas.drawTextSpans(
          [
            PdfTextSpan(regular, 12, 'before'),
            PdfTextSpan(bold, 7, 'mark', x: 40, rise: 4),
            PdfTextSpan(regular, 12, 'after', x: 60),
          ],
          50,
          700,
        );
      });
      expect('BT '.allMatches(content), hasLength(1));
      expect('ET '.allMatches(content), hasLength(1));
      final text = content.substring(
        content.indexOf('BT '),
        content.indexOf('ET ') + 3,
      );
      expect(
        text,
        matches(
          RegExp(
            r'BT 50 700 Td /F\d+ 12 Tf \[\(before\)\]TJ '
            r'/F\d+ 7 Tf 4 Ts 40 0 Td \[\(mark\)\]TJ '
            r'/F\d+ 12 Tf 0 Ts 20 0 Td \[\(after\)\]TJ ET ',
          ),
        ),
      );
    },
  );

  test('Pdf text spans without rise or spans write nothing extra', () async {
    final empty = await _content(
      (pdf, canvas) => canvas.drawTextSpans([], 0, 0),
    );
    expect(empty, isNot(contains('BT ')));
    final plain = await _content((pdf, canvas) {
      canvas.drawTextSpans(
        [PdfTextSpan(PdfFont.helvetica(pdf), 10, 'a')],
        1,
        2,
      );
    });
    expect(plain, matches(RegExp(r'BT 1 2 Td /F\d+ 10 Tf \[\(a\)\]TJ ET ')));
  });
}
