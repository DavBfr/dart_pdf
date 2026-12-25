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

import 'package:pdf/widgets.dart';
import 'package:test/test.dart';

void main() {
  final helvetica = Font.helvetica();
  final courier = Font.courier();
  final times = Font.times();

  group('TextStyle.copyWith(font:)', () {
    test('replaces the font of a style that already has one', () {
      final style = TextStyle(font: helvetica).copyWith(font: courier);
      expect(style.font, same(courier));
    });

    test('replaces the font of the default style', () {
      final style = TextStyle.defaultStyle().copyWith(font: courier);
      expect(style.font, same(courier));
    });

    test('only replaces the face of the resulting weight and style', () {
      for (final weight in FontWeight.values) {
        for (final fontStyle in FontStyle.values) {
          final base = TextStyle.defaultStyle();
          final style = base.copyWith(
            font: courier,
            fontWeight: weight,
            fontStyle: fontStyle,
          );
          final bold = weight == FontWeight.bold;
          final italic = fontStyle == FontStyle.italic;

          expect(style.font, same(courier));
          expect(
            style.fontNormal,
            same(!bold && !italic ? courier : base.fontNormal),
          );
          expect(
            style.fontBold,
            same(bold && !italic ? courier : base.fontBold),
          );
          expect(
            style.fontItalic,
            same(!bold && italic ? courier : base.fontItalic),
          );
          expect(
            style.fontBoldItalic,
            same(bold && italic ? courier : base.fontBoldItalic),
          );
        }
      }
    });

    test('an explicit face takes precedence', () {
      final style = TextStyle(
        font: helvetica,
      ).copyWith(font: courier, fontNormal: times);
      expect(style.font, same(times));
    });
  });

  test('TextStyle.apply(font:) replaces the font', () {
    final style = TextStyle(font: helvetica).apply(font: courier);
    expect(style.font, same(courier));
  });

  test('TextStyle.merge does not use a bold face for normal text', () {
    final style = TextStyle(
      font: helvetica,
    ).merge(TextStyle(fontBold: courier));
    expect(style.fontNormal, same(helvetica));
    expect(style.fontBold, same(courier));
  });
}
