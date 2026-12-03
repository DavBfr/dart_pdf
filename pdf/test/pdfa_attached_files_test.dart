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

import 'package:pdf/pdf.dart';
import 'package:test/test.dart';

void main() {
  group('PdfaAttachedFiles', () {
    test(
      'uses UTF-8 byte length for /Params /Size on non-ASCII content',
      () async {
        const xml =
            '<?xml version="1.0" encoding="UTF-8"?>'
            '<Invoice>Société Générale — 1 250,00 €</Invoice>';
        final utf8Bytes = utf8.encode(xml);
        expect(utf8Bytes.length, greaterThan(xml.codeUnits.length));

        final doc = PdfDocument(compress: false);
        PdfPage(doc);
        PdfaAttachedFiles(doc, [
          PdfaAttachedFile(name: 'factur-x.xml', data: xml),
        ]);

        final pdfBytes = await doc.save();
        final pdfText = latin1.decode(pdfBytes);

        expect(pdfText, contains('/Type/EmbeddedFile'));
        expect(pdfText, contains('/Subtype/text#2fxml'));
        expect(pdfText, contains('/Size ${utf8Bytes.length}'));
        expect(pdfText, isNot(contains('/Size ${xml.codeUnits.length}')));
        expect(pdfText, contains('/Length ${utf8Bytes.length}'));
        expect(_containsSublist(pdfBytes, utf8Bytes), isTrue);
      },
    );

    test(
      'includes both /F and /UF in /EF referencing the same stream',
      () async {
        final doc = PdfDocument(compress: false);
        PdfPage(doc);
        PdfaAttachedFiles(doc, [
          PdfaAttachedFile(name: 'factur-x.xml', data: '<invoice/>'),
        ]);

        final pdfText = latin1.decode(await doc.save());

        expect(pdfText, contains('/Type/Filespec'));
        expect(pdfText, contains('/F(factur-x.xml)'));
        expect(pdfText, contains('/UF(factur-x.xml)'));
        expect(
          RegExp(r'/EF<</F (\d+ 0 R)/UF \1>>').hasMatch(pdfText),
          isTrue,
          reason:
              '/EF must include both /F and /UF pointing to the same object',
        );
      },
    );

    test(
      'formats /Params /ModDate in UTC for explicit and local DateTime',
      () async {
        final utcDate = DateTime.utc(2026, 3, 15, 10, 20, 30);
        final localDate = DateTime(2026, 6, 15, 14, 30, 45);
        final expectedLocalUtc = _formatPdfUtcDate(localDate.toUtc());

        final doc = PdfDocument(compress: false);
        PdfPage(doc);
        PdfaAttachedFiles(doc, [
          PdfaAttachedFile(name: 'utc.xml', data: '<a/>', modDate: utcDate),
          PdfaAttachedFile(name: 'local.xml', data: '<b/>', modDate: localDate),
        ]);

        final pdfText = latin1.decode(await doc.save());

        expect(pdfText, contains('/ModDate(D:20260315102030Z)'));
        expect(pdfText, contains('/ModDate($expectedLocalUtc)'));
      },
    );

    test(
      'defaults /Params /ModDate to current UTC time when omitted',
      () async {
        final before = DateTime.now().toUtc().subtract(
          const Duration(seconds: 2),
        );
        final doc = PdfDocument(compress: false);
        PdfPage(doc);
        PdfaAttachedFiles(doc, [
          PdfaAttachedFile(name: 'factur-x.xml', data: '<invoice/>'),
        ]);

        final pdfText = latin1.decode(await doc.save());
        final after = DateTime.now().toUtc().add(const Duration(seconds: 2));

        final match = RegExp(
          r'/ModDate\(D:(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})Z\)',
        ).firstMatch(pdfText);
        expect(match, isNotNull);

        final parsed = DateTime.utc(
          int.parse(match!.group(1)!),
          int.parse(match.group(2)!),
          int.parse(match.group(3)!),
          int.parse(match.group(4)!),
          int.parse(match.group(5)!),
          int.parse(match.group(6)!),
        );
        expect(parsed.isAfter(before), isTrue);
        expect(parsed.isBefore(after), isTrue);
      },
    );

    test(
      'omits /Desc when description is null and emits it when provided',
      () async {
        final docWithoutDesc = PdfDocument(compress: false);
        PdfPage(docWithoutDesc);
        PdfaAttachedFiles(docWithoutDesc, [
          PdfaAttachedFile(name: 'factur-x.xml', data: '<invoice/>'),
        ]);
        final textWithoutDesc = latin1.decode(await docWithoutDesc.save());
        expect(textWithoutDesc, isNot(contains('/Desc')));

        final docWithDesc = PdfDocument(compress: false);
        PdfPage(docWithDesc);
        PdfaAttachedFiles(docWithDesc, [
          PdfaAttachedFile(
            name: 'factur-x.xml',
            data: '<invoice/>',
            description: 'Factur-X XML invoice data',
          ),
        ]);
        final textWithDesc = latin1.decode(await docWithDesc.save());
        expect(textWithDesc, contains('/Desc(Factur-X XML invoice data)'));
      },
    );

    test(
      'preserves multiple attachments and deprecated AFRelationship',
      () async {
        final doc = PdfDocument(compress: false);
        PdfPage(doc);
        final attached = PdfaAttachedFiles(doc, [
          PdfaAttachedFile(
            name: 'factur-x.xml',
            data: '<invoice/>',
            afRelationship: '/Data',
          ),
          PdfaAttachedFile(
            name: 'source.xml',
            data: '<source/>',
            // ignore: deprecated_member_use_from_same_package
            AFRelationship: '/Source',
          ),
        ]);

        expect(attached.isNotEmpty, isTrue);

        final pdfText = latin1.decode(await doc.save());
        expect(pdfText, contains('/AFRelationship/Data'));
        expect(pdfText, contains('/AFRelationship/Source'));
        expect(
          RegExp(r'/EF<</F (\d+ 0 R)/UF \1>>').allMatches(pdfText).length,
          2,
        );
      },
    );
  });
}

String _formatPdfUtcDate(DateTime utc) {
  final y = utc.year.toString().padLeft(4, '0');
  final m = utc.month.toString().padLeft(2, '0');
  final d = utc.day.toString().padLeft(2, '0');
  final hh = utc.hour.toString().padLeft(2, '0');
  final mm = utc.minute.toString().padLeft(2, '0');
  final ss = utc.second.toString().padLeft(2, '0');
  return 'D:$y$m$d$hh$mm${ss}Z';
}

bool _containsSublist(Uint8List haystack, List<int> needle) {
  for (var i = 0; i <= haystack.length - needle.length; i++) {
    var matched = true;
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) {
        matched = false;
        break;
      }
    }
    if (matched) {
      return true;
    }
  }
  return false;
}
