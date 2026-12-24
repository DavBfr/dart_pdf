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

import 'package:image/image.dart' as im;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart';
import 'package:test/test.dart';

/// Renders an SVG holding one `<image>` with [bytes] as a data URI and
/// returns the images written to the document.
Future<List<PdfImage>> renderDataUri(String mime, Uint8List bytes) async {
  final svg =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10">'
      '<image href="data:$mime;base64,${base64.encode(bytes)}" '
      'width="10" height="10"/></svg>';

  final pdf = Document();
  pdf.addPage(Page(build: (context) => SvgImage(svg: svg)));
  await pdf.save();
  return pdf.document.objects.whereType<PdfImage>().toList();
}

/// The RGB stream of the only colour image in [images].
List<int> rgbOf(List<PdfImage> images) {
  final rgb = images
      .where((i) => i.params['/ColorSpace'] == const PdfName('/DeviceRGB'))
      .single;
  return rgb.buf.output();
}

void main() {
  test('SVG image with a 1-bit palette PNG', () async {
    final palette = im.PaletteUint8(2, 3)
      ..setRgb(0, 255, 255, 255)
      ..setRgb(1, 0, 0, 0);
    final image = im.Image(
      width: 300,
      height: 300,
      format: im.Format.uint1,
      palette: palette,
    );
    image.getPixel(0, 0).index = 1;

    final rgb = rgbOf(await renderDataUri('image/png', im.encodePng(image)));
    expect(rgb.length, 300 * 300 * 3);
    expect(rgb.sublist(0, 6), [0, 0, 0, 255, 255, 255]);
  });

  test('SVG image with a grayscale PNG', () async {
    final image = im.Image(width: 4, height: 4, numChannels: 1)
      ..clear(im.ColorUint8.rgb(90, 90, 90));

    final rgb = rgbOf(await renderDataUri('image/png', im.encodePng(image)));
    expect(rgb, List.filled(4 * 4 * 3, 90));
  });

  test('SVG image with an RGB PNG', () async {
    final image = im.Image(width: 4, height: 4)
      ..clear(im.ColorUint8.rgb(200, 30, 60));

    final rgb = rgbOf(await renderDataUri('image/png', im.encodePng(image)));
    expect(rgb, [
      for (var i = 0; i < 4 * 4; i++) ...[200, 30, 60],
    ]);
  });

  test('SVG image with a 16-bit RGBA PNG', () async {
    final image = im.Image(
      width: 4,
      height: 4,
      format: im.Format.uint16,
      numChannels: 4,
    );
    for (final p in image) {
      p
        ..r = 0xffff
        ..g = 0
        ..b = 0x8080
        ..a = 0xffff;
    }

    final images = await renderDataUri('image/png', im.encodePng(image));
    expect(rgbOf(images), [
      for (var i = 0; i < 4 * 4; i++) ...[255, 0, 128],
    ]);
  });

  test('SVG image with a JPEG', () async {
    final image = im.Image(width: 8, height: 8)
      ..clear(im.ColorUint8.rgb(200, 30, 60));
    final jpeg = im.encodeJpg(image);

    final images = await renderDataUri('image/jpeg', jpeg);
    expect(images, hasLength(1));
    expect(images.single.params['/Filter'], const PdfName('/DCTDecode'));
    expect(images.single.buf.output(), jpeg);
  });
}
