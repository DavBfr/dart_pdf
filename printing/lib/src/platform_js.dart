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
  r'\b(?:iPhone|iPad|iPod)\b.*\bVersion/\S+ Mobile/\S+ Safari/',
);

bool supportsIframePrinting(String userAgent) {
  if (userAgent.contains('Mobile')) {
    // Mobile Safari can print the PDF in an iframe after asynchronous layout.
    // Other iOS browsers also advertise Safari but have their own product token.
    return _mobileSafari.hasMatch(userAgent);
  }
  return userAgent.contains('Chrome') ||
      userAgent.contains('Safari') ||
      userAgent.contains('Firefox');
}
