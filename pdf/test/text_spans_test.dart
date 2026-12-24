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

String _textObject(String content, [int index = 0]) {
  final start = content.indexOf('BT ', index);
  return content.substring(start, content.indexOf('ET ', start) + 3);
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
      expect(
        _textObject(content),
        matches(
          RegExp(
            r'^BT 50 700 Td 0 Tc 0 Tw 100 Tz 0 Tr '
            r'/F\d+ 12 Tf 0 Ts \[\(before\)\]TJ '
            r'/F\d+ 7 Tf 4 Ts 40 0 Td \[\(mark\)\]TJ '
            r'/F\d+ 12 Tf 0 Ts 20 0 Td \[\(after\)\]TJ ET $',
          ),
        ),
      );
    },
  );

  test('Pdf text spans with no spans write nothing', () async {
    final empty = await _content(
      (pdf, canvas) => canvas.drawTextSpans([], 0, 0),
    );
    expect(empty, isNot(contains('BT ')));
  });

  test(
    'Pdf text spans reset the text matrix when the next origin is equal',
    () async {
      final content = await _content((pdf, canvas) {
        final font = PdfFont.helvetica(pdf);
        final small = PdfFont.courier(pdf);
        canvas.drawTextSpans(
          [
            PdfTextSpan(font, 24, 'base'),
            PdfTextSpan(small, 10, 'mark', x: 0, rise: 8),
            PdfTextSpan(font, 24, 'next', x: 0),
          ],
          50,
          700,
        );
      });
      expect(
        _textObject(content),
        matches(
          RegExp(
            r'^BT 50 700 Td 0 Tc 0 Tw 100 Tz 0 Tr '
            r'/F\d+ 24 Tf 0 Ts \[\(base\)\]TJ '
            r'/F\d+ 10 Tf 8 Ts 0 0 Td \[\(mark\)\]TJ '
            r'/F\d+ 24 Tf 0 Ts 0 0 Td \[\(next\)\]TJ ET $',
          ),
        ),
      );
    },
  );

  test('Pdf text spans of one font write it once', () async {
    final content = await _content((pdf, canvas) {
      final font = PdfFont.helvetica(pdf);
      canvas.drawTextSpans(
        [PdfTextSpan(font, 10, 'a'), PdfTextSpan(font, 10, 'b', x: 8)],
        1,
        2,
      );
    });
    expect(
      _textObject(content),
      matches(
        RegExp(
          r'^BT 1 2 Td 0 Tc 0 Tw 100 Tz 0 Tr /F\d+ 10 Tf 0 Ts '
          r'\[\(a\)\]TJ 8 0 Td \[\(b\)\]TJ ET $',
        ),
      ),
    );
  });

  test(
    'Pdf text spans reset repeated nonzero origins and move backwards',
    () async {
      final content = await _content((pdf, canvas) {
        final font = PdfFont.helvetica(pdf);
        canvas.drawTextSpans(
          [
            PdfTextSpan(font, 10, 'first', x: 30),
            PdfTextSpan(font, 10, 'overlap', x: 30),
            PdfTextSpan(font, 10, 'back', x: -10),
          ],
          50,
          700,
        );
      });
      expect(
        _textObject(content),
        matches(
          RegExp(
            r'^BT 50 700 Td 0 Tc 0 Tw 100 Tz 0 Tr '
            r'/F\d+ 10 Tf 0 Ts 30 0 Td \[\(first\)\]TJ '
            r'0 0 Td \[\(overlap\)\]TJ -40 0 Td \[\(back\)\]TJ ET $',
          ),
        ),
      );
    },
  );

  test('Pdf text spans reset a rise of a single span, also negative', () async {
    final content = await _content((pdf, canvas) {
      final font = PdfFont.helvetica(pdf);
      canvas
        ..drawTextSpans([PdfTextSpan(font, 10, 'up', rise: 3)], 0, 0)
        ..drawTextSpans([PdfTextSpan(font, 10, 'down', rise: -2.5)], 0, 0);
    });
    expect(
      _textObject(content),
      matches(RegExp(r'/F\d+ 10 Tf 3 Ts \[\(up\)\]TJ 0 Ts ET $')),
    );
    expect(
      _textObject(content, content.indexOf('ET ') + 3),
      matches(RegExp(r'/F\d+ 10 Tf -2\.5 Ts \[\(down\)\]TJ 0 Ts ET $')),
    );
  });

  test(
    'Pdf text spans apply a rendering mode to all spans and reset it',
    () async {
      final content = await _content((pdf, canvas) {
        final font = PdfFont.helvetica(pdf);
        canvas.drawTextSpans(
          [PdfTextSpan(font, 10, 'a'), PdfTextSpan(font, 12, 'b', x: 8)],
          0,
          0,
          mode: PdfTextRenderingMode.stroke,
        );
      });
      final text = _textObject(content);
      expect(text, startsWith('BT 0 0 Td 0 Tc 0 Tw 100 Tz 1 Tr '));
      expect(' Tr '.allMatches(text), hasLength(2));
      expect(text, endsWith('0 Tr ET '));
    },
  );

  test('Pdf text spans do not inherit state left by drawString', () async {
    final content = await _content((pdf, canvas) {
      final font = PdfFont.helvetica(pdf);
      canvas
        ..drawString(
          font,
          10,
          'x',
          0,
          0,
          rise: 5,
          charSpace: 2,
          wordSpace: 3,
          scale: 0.5,
          mode: PdfTextRenderingMode.stroke,
        )
        ..drawTextSpans([PdfTextSpan(font, 10, 'y')], 0, 0);
    });
    expect(
      _textObject(content, content.indexOf('ET ') + 3),
      matches(
        RegExp(
          r'^BT 0 0 Td 0 Tc 0 Tw 100 Tz 0 Tr /F\d+ 10 Tf 0 Ts '
          r'\[\(y\)\]TJ ET $',
        ),
      ),
    );
  });
}
