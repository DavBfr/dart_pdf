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

import 'package:flutter_test/flutter_test.dart';
import 'package:printing/src/platform_js.dart';

void main() {
  const iphone =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 17_6 like Mac OS X) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko)';
  const ipad =
      'Mozilla/5.0 (iPad; CPU OS 17_6 like Mac OS X) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko)';
  const mobileSafari = 'Version/17.6 Mobile/15E148 Safari/604.1';

  test('Safari on iPhone and iPad prints in an iframe', () {
    expect(supportsIframePrinting('$iphone $mobileSafari'), isTrue);
    expect(supportsIframePrinting('$ipad $mobileSafari'), isTrue);
  });

  test('a Safari signature with an extra browser token keeps the PDF link', () {
    expect(supportsIframePrinting('$iphone $mobileSafari Brave'), isFalse);
    expect(
      supportsIframePrinting('$iphone OtherBrowser/1.0 $mobileSafari'),
      isFalse,
    );
  });

  test('other mobile browsers keep the existing PDF link', () {
    for (final browser in ['CriOS/128.0', 'FxiOS/130.0', 'EdgiOS/128.0']) {
      expect(
        supportsIframePrinting(
          '$iphone $browser Mobile/15E148 Safari/605.1.15',
        ),
        isFalse,
        reason: browser,
      );
    }
    expect(
      supportsIframePrinting('Linux Android Chrome/128.0 Mobile Safari/537.36'),
      isFalse,
    );
    expect(
      supportsIframePrinting(
        'Linux Android Version/4.0 Chrome/128.0 Mobile Safari/537.36',
      ),
      isFalse,
    );
    expect(supportsIframePrinting('$iphone Mobile/15E148'), isFalse);
  });

  test('desktop browsers retain their existing print path', () {
    for (final browser in [
      'Chrome/128.0 Safari/537.36',
      'Version/17.6 Safari/605.1.15',
      'Firefox/128.0',
    ]) {
      expect(supportsIframePrinting(browser), isTrue, reason: browser);
    }
    expect(supportsIframePrinting('unknown'), isFalse);
  });
}
