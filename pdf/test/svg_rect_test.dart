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

import 'package:pdf/pdf.dart';
import 'package:pdf/src/svg/brush.dart';
import 'package:pdf/src/svg/painter.dart';
import 'package:pdf/src/svg/parser.dart';
import 'package:pdf/src/svg/path.dart';
import 'package:test/test.dart';
import 'package:xml/xml.dart';

SvgPath _rect(String radius) {
  final xml = XmlDocument.parse(
    '<svg viewBox="0 0 200 200" xmlns="http://www.w3.org/2000/svg">'
    '<rect x="10" y="20" width="100" height="40" $radius/></svg>',
  );
  final painter = SvgPainter(
    SvgParser(xml: xml),
    null,
    PdfDocument(),
    const PdfRect(0, 0, 200, 200),
  );
  return SvgPath.fromRectXml(
    xml.rootElement.childElements.first,
    painter,
    SvgBrush.defaultContext,
  );
}

void main() {
  group('SVG rect corner radii', () {
    test('are kept when they fit', () {
      expect(_rect('rx="10"').d, _rect('rx="10" ry="10"').d);
      expect(_rect('rx="10"').d, contains('a 10.0 10.0 '));
    });

    test('are limited to half the width and height', () {
      expect(_rect('rx="30"').d, _rect('rx="30" ry="20"').d);
      expect(_rect('rx="80" ry="5"').d, _rect('rx="50" ry="5"').d);
      expect(_rect('rx="999"').d, _rect('rx="50" ry="20"').d);
    });

    test('do not draw outside of the rect', () {
      final box = _rect('rx="999"').boundingBox();
      expect(box.left, closeTo(10, 0.01));
      expect(box.bottom, closeTo(20, 0.01));
      expect(box.width, closeTo(100, 0.01));
      expect(box.height, closeTo(40, 0.01));
    });
  });
}
