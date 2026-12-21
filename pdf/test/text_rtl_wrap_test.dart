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
import 'dart:typed_data';

import 'package:pdf/widgets.dart';
import 'package:test/test.dart';

import 'utils.dart';

/// One text run of a page content stream: where it starts and the glyphs it
/// draws. The font is subset with an identity encoding, so glyph codes are only
/// comparable inside the same document.
class _Run {
  _Run(this.x, this.y, this.glyphs);

  final double x;
  final double y;
  final String glyphs;
}

final _runPattern = RegExp(r'(-?[\d.]+) (-?[\d.]+) Td \[<([0-9a-fA-F]+)>\]TJ');

/// The text runs of each page, in drawing order.
///
/// The document is saved uncompressed, so the content streams are plain text.
List<List<_Run>> _pageRuns(Uint8List bytes) {
  final text = latin1.decode(bytes);
  return text
      .split('endstream')
      .where((stream) => stream.contains('Td [<'))
      .map(
        (stream) => _runPattern
            .allMatches(stream)
            .map((m) => _Run(
                  double.parse(m.group(1)!),
                  double.parse(m.group(2)!),
                  m.group(3)!,
                ))
            .toList(),
      )
      .toList();
}

void main() {
  test('a wrapped RTL paragraph keeps the order of a Latin run', () async {
    final font = loadFont('hacen-tunisia.ttf');
    final style = TextStyle(font: font, fontSize: 14);

    final pdf = Document(compress: false);
    pdf.addPage(
      Page(
        build: (context) => SizedBox(
          width: 200,
          child: Text(
            'قررت أن أقوم برحلة استكشافية إلى the historical old town',
            style: style,
            textDirection: TextDirection.rtl,
          ),
        ),
      ),
    );
    // Reference page: the same font, one Latin word per line. It gives the
    // glyph codes of each word in this document's subset.
    pdf.addPage(
      Page(
        build: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final word in <String>['the', 'historical', 'old', 'town'])
              Text(word, style: style),
          ],
        ),
      ),
    );

    final pages = _pageRuns(await pdf.save());
    expect(pages, hasLength(2));

    final runs = pages[0];
    final reference = pages[1];
    expect(reference, hasLength(4));
    final the = reference[0].glyphs;
    final historical = reference[1].glyphs;
    final old = reference[2].glyphs;
    final town = reference[3].glyphs;

    // Two lines: the Latin run is split by the line break.
    final firstLineY = runs.first.y;
    final firstLine = runs.where((r) => r.y == firstLineY).toList();
    final secondLine = runs.where((r) => r.y != firstLineY).toList();
    expect(firstLine, hasLength(7));
    expect(secondLine, hasLength(3));

    // 'the' is the leftmost run of the first line: the Arabic words follow it
    // to the right, and the rest of the Latin run wraps to the next line.
    // Before the fix the whole paragraph was reordered before wrapping, which
    // left 'town' alone at the end of the first line.
    expect(firstLine.last.glyphs, the);

    // The wrapped part reads left to right in its own order.
    secondLine.sort((a, b) => a.x.compareTo(b.x));
    expect(
      secondLine.map((r) => r.glyphs).toList(),
      <String>[town, old, historical],
    );
  });
}
