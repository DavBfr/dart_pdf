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

const isAndroid = false;

final _mobileSafari = RegExp(
  r'^Mozilla/5\.0 \((?:iPhone|iPad|iPod); [^)]*\) '
  r'AppleWebKit/[\d.]+ \(KHTML, like Gecko\) '
  r'Version/[\d.]+ Mobile/[a-zA-Z0-9]+ Safari/[\d.]+$',
);

bool supportsIframePrinting(String userAgent) {
  if (userAgent.contains('Mobile')) {
    // Match the complete Safari signature. Browsers with extra product tokens
    // can print the enclosing tab instead of the PDF in the iframe.
    return _mobileSafari.hasMatch(userAgent);
  }
  return userAgent.contains('Chrome') ||
      userAgent.contains('Safari') ||
      userAgent.contains('Firefox');
}
