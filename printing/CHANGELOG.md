# Changelog

## 6.0.1

- Web: fix `Printing.raster` dropping text that needs a predefined CMap, such as Japanese text in a font that is not embedded, by passing the location of the CMaps to pdf.js (#1999) [shu421]
- Windows: the `layoutPdf` print dialog starts with the paper of the default printer, or else the standard paper, that has the size of `format`, instead of a custom paper size that many drivers ignore; the classic dialog also selects that paper when the user picks another printer (#1800, #1425) [ccromjongh]

## 6.0.0

- Migrate to the `material_ui` package from the deprecated `flutter/material.dart` [xclud]
- Require Flutter 3.47.0 and Dart 3.13.0, as required by `material_ui`

## 5.16.0

- Fix PDF printing in Safari on iOS by printing in an iframe instead of opening a Blob URL in a new tab [mathis6787]
- Fix the iOS `layoutPdf` print dialog freezing when the paper size is changed (#2036) [dpatel-jac]
- Fit finished iOS documents (`dynamicLayout: false`) to the paper: centre and shrink pages larger than the printable area, rotate pages whose orientation differs from the paper's, and take the paper orientation from the first page [ftrippel]
- Fix Android `convertHtml` hanging with a left margin, with margins wider than the page, and when its WebView is garbage collected during the conversion [rodrifelix99]
- Fix iOS `Printing.raster` drawing a page displaced and clipped when its CropBox is not at the top right of its MediaBox (#1572) [MjnMixael]
- Dispose the temporary image in `PdfRaster.toPng` [palmoni5]
- Render the latest PDF preview request after a slow build [palmoni5]
- Share one in-flight download in `PdfMemoryCache` [palmoni5]
- Add `Printing.listPaperSizes` and `PrinterPaper` to list the paper sizes a printer supports (Windows)
- Add `paper` to `Printing.directPrintPdf` to print on one of those papers, keeping the other settings of the printer driver such as borderless printing, regardless of `usePrinterSettings` (Windows)
- Windows: select the paper of the printer that matches `format` when `usePrinterSettings` is false, instead of a custom paper size that many drivers ignore (#1425)
- Add `windowHandle` (Windows) and `viewId` (macOS) to `layoutPdf` and `directPrintPdf`, and `viewId` to `sharePdf`: the dialogs stay owned by that window for the whole job, even when focus moves while the document is prepared. If that window was closed or hidden, the job completes with `false` instead of opening on another window
- Fix the Windows print dialog not being owned by the window that started the job with multiple windows
- Fix the Windows file dialog of print-to-file printers (Microsoft Print to PDF, XPS Document Writer, `FILE:` port) opening without an owner window, possibly behind the app: the file name is now asked in a dialog owned by the app window, and cancelling it or a failing `StartDoc` completes the job
- Fix `directPrintPdf` on Windows never completing when the printer cannot be opened
- Fix Windows printing, `listPrinters` and `raster` blocking the UI thread: they now run on a dedicated print thread that serializes PDFium calls
- Fix a Windows crash in `directPrintPdf` when the printer driver cannot be queried: the `DC_EXTRA` error value `-1` was used as the size of the driver data
- Fix Windows printing to a printer whose driver reports no device metrics: the page size reached `onLayout` as NaN or infinity; the job now completes with an error instead
- Initialize PDFium on Windows on first use instead of at plugin registration, and destroy it only if the plugin initialized it
- Add the `PRINTING_PDFIUM_DIR` CMake option on Windows to use an existing PDFium build instead of downloading one
- Fix the Windows build bundling a `pdfium.dll` found on `PATH` instead of the one it compiles against
- Load PDFium on Windows from a private `pdfium_printing.dll` next to the plugin, so it no longer shares its non-thread-safe global state with another `pdfium.dll` loaded by the application
- Download PDFium 5200 for Windows through the GitHub release asset API, verify the archive SHA-256, and fall back to the release URL
- Fix print jobs on Linux never being released and `layoutPdf` not completing when the document cannot be spooled: each job now holds its own reference to the method channel, sends `onCompleted` once on completion, cancellation or a spool error, and is deleted afterwards. The selected printer is no longer kept in a process-wide global, and the printer and page setup chosen in the print dialog are retained until the job is created
- Fix `raster` blocking the GTK main thread on Linux: pages are rendered by PDFium on a background worker and delivered on the main thread; empty documents, invalid page sizes and bitmaps complete with an error
- Load PDFium on Linux in a private linker namespace (`dlmopen`) from a bundled `libpdfium_printing.so`, so its global state and symbols are not shared with another PDFium loaded by the application, and the plugin no longer links `libpdfium.so`
- Add the `PRINTING_PDFIUM_DIR` CMake option (or environment variable) on Linux to use an existing PDFium build instead of downloading one
- Fix `layoutPdf` and `directPrintPdf` never completing on Linux when the `onLayout` callback throws: the job is now cancelled and completes with the error, as on Android, iOS and macOS
- Fix `OutOfMemoryError` when rastering PDF pages on Android: compress to PNG natively (`Bitmap.compress`) right after rendering instead of shipping the raw `ARGB_8888` buffer across the `MethodChannel` — a single large page could require a multi-ten-megabyte contiguous allocation just to cross the channel, on top of the bitmap and the codec's own copy of it. Same fix applied to iOS (`CGImageDestination`). `PdfRaster`/`method_channel.dart` gain `PngPdfRaster`, mirroring the `_WebPdfRaster` pattern already used on web: `toPng()` returns the bytes as-is, with no decode/re-encode round trip. Fixes #1805

## 5.15.1

- Fix iOS use-after-free crash in `CGPDFDocumentGetNumberOfPages`: UIKit reads the PDF document from a background page-count thread while dynamic layout replaces it on the main thread; document access is now lock-guarded
- Fix GHSA-hq66-cqwq-w95j: update pdf.js to 6.2.108
- Fix `RangeError` in `PdfPreviewRaster._raster` when the preview is disposed while a page is being rasterized: re-check `mounted` after awaiting `page.toPng()`, since `dispose()` clears `pages` and the resumed continuation would write to a stale index [PiotrWpl]
- Fix layoutPdf hanging forever in iOS App Store builds: return the document via the method-channel reply instead of a dlsym FFI callback, whose symbols are stripped from statically linked (Swift Package Manager) apps by distribution builds
- Fix iOS/macOS crash (force-unwrapped CGDataProvider) when layoutPdf receives empty or malformed document data
- Fix iOS `convertHtml` crash on iOS 26+ (UISceneDelegate lifecycle): resolve the key window from `connectedScenes` instead of the deprecated `delegate.window`/`keyWindow` lookup [Bilonik]
- Fix Windows memory initialization in `print_job.cpp`: use `dmSize + dmDriverExtra` instead of `sizeof(DEVMODE)` for `ZeroMemory` — `DEVMODE` is a variable-length struct [timothee-escandell]
- Fix Windows and Linux callbacks being routed to the wrong isolate with multiple `FlutterEngine`s (multi-window): the method channel is now owned by the plugin instance instead of a global
- Fix PDFium being destroyed on Windows while another plugin instance is still using it: the library is now reference counted on Windows and Linux
- Fix `TypeError` when reading `dartPdfJsBaseUrl` for a local Pdf.js path on web [khlebobul]

## 5.15.0

- Fix CVE-2024-4367: load pdf.js via ESM import (pdf.js 5.7.284)
- Fix lint issues
- Add Swift Package Manager support
- Fix iOS crash in pickPrinter when the selected printer has a nil URL
- fix printing web override and update pdf dependencies
- Fix Windows PDFium lifecycle
- Implementing support for modern print dialog on windows
- Fix thread issues on iOS and MacOS printing plugin
- Use random starting point for job IDs
- PrintJob list shared between instances to avoid problems with multiple windows.
- Fixed deadlock on macOS with newer Flutter versions & added filtering of redundant pdf layout requests.
- Update min dart sdk to 3.12.0

## 5.14.3

- Update according to breaking changes in the new AssetManifest API [Pierre Fellendael]

## 5.14.2

- Fix wasm dart.pub warning

## 5.14.0

- Replace WebView with WKWebView on macOS
- Upgrade archive [CodeDoctor]
- Fix wasm import [CodeDoctor]

## 5.13.4

- Improve Web Browser detection logic

## 5.13.3

- Update gfonts [Minh-Danh]
- Add compatibility with web 1.1.0

## 5.13.2

- Added new printing output type value on iOS [Matteo Ricupero]
- Workaround for iOS bug and force paper size [Matteo Ricupero]
- Update package:web [Sabin Neupane]
- Force the latest version of pdf_widget_wrapper
- Tighten dependencies
- Update Android build settings

## 5.13.1

- Fix Flutter SDK Minimum version

## 5.13.0

- Migrate to package:web and dart:js_interop
- Set Flutter 3.19 as minimal version
- Fix lints

## 5.12.0

- Refactor html imports
- Implement PdfActionBarTheme for actions bar and add method scrollToPage [Aleksei]
- Update cursors in zoom mode for web [Aleksei]
- Output image sized to cropBox instead of mediaBox (iOS) [garrettApproachableGeek]
- Replace Activity with Context for Service Compatibility (Android) [Heinrich]
- Deprecate support for `convertHtml`
- Implement alternative location for PDF.js [Aleksei]

## 5.11.1

- Use pdfDpi on CPP lib
- set PDFIUM_ARCH according to FLUTTER_TARGET_PLATFORM [nik012003]
- Make pdf background transparent on windows and linux [Mohammad Rasim]

## 5.11.0

- Set Flutter 3.10 as the minimum version
- Fix web builds with Flutter 3.10
- Fix cmake build on Linux and Windows

## 5.10.4

- Update Google Fonts
- Fix CMP0135 policy issue [Jemis Goti]
- Fix raster crash on iOS and MacOS [Eduardo Vital Alencar Cunha]
- Fix wrong format in directPrintPdf [<AlhasanAlQaisi>]
- Add compatibility with Android Gradle Plugin 8.0 [asaarnak]
- Add compatibility with Flutter 3.10
- Re-init UIPrinter cause issues with delegate [Hasan]

## 5.10.3

- Check if widget is mounted before setState [asaarnak]

## 5.10.2

- Fix Flutter 3.9 deprecations
- Improve podspec files

## 5.10.1

- Fix loading pdfjs in debug mode

## 5.10.0

- Remove deprecated Android embedding
- Add custom pages builder to PdfPreview widget [Milad akarie]
- Update Image dependency
- Fix canChangeOrientation option not appearing bug [Bilal Raja]
- Add Support cmaps option on printing web [Koji Wakamiya]
- Add Flutter 3.7 compatibility

## 5.9.3

- Add an option to shrinkwrap preview and set scrollablePhysics [Damian Bast]
- Resolve driver compatibility issues on Windows [Alban]

## 5.9.2

- Added mounted check for setState in printing>preview>raster [Julius Alibrown]
- Added showsCopies option to print panel [Benjamin Kraatz]
- Support latest version of package:ffi [Xavier Hainaux]
- Update Pdfium to version 5200

## 5.9.1

- iOS: Set cutLength to be currentSize.height [Liam Downey]
- Add Flutter 3 warning workaround
- Improve PdfPreview memory consumption
- Clean up memory usage when using pdf.js [Garrett]
- Specify the device's temp folder on Android [Álvaro Claro]

## 5.9.0

- Typo: change "DownloadbleFont" to "DownloadableFont"
- Remove default .pdf extension added to the Android printJob

## 5.8.0

- PdfPreview supports generic Widgets as actions

## 5.7.5

- Update SWIFT code formatter to version 5
- Fix Xcode 13.3 out of memory issue

## 5.7.4

- Fix orientation not changing
- Fix compilation issues with Swift 6 [Cedric Tegenkamp]

## 5.7.3

- Fix crash when Android load a PDF file which had password
- Fix PdfPreview page format and orientation updates
- Update Pdfium version to 4929
- Automatic pdf.js library loading

## 5.7.2

- Fix dispose state issue
- Add onPageFormatChanged event
- Fix raster quality on Android
- Use a CDN for emoji and cupertino fonts
- Improved Android rendering
- Add dpi attribute to PdfPreview

## 5.7.1

- Update Google Fonts, fixes documentation issues

## 5.7.0

- Fix imports for Dart 2.15
- Fix print dialog crash on Linux
- Fix directPrint printer selection on macOS
- Fix AssetManifest
- Update Google Fonts
- Add a default theme initializer
- Use RENDER_MODE_FOR_DISPLAY on Android
- Enable usage of printer's settings on Windows [Alban Lecuivre]
- Update android projects (mavenCentral, compileSdkVersion 30, gradle:4.1.0)
- Use syscall(SYS_memfd_create) instead of glibc function memfd_create [Obezyan]
- Fix directPrint issue with iOS 15
- Improve PdfPreview actions

## 5.6.6

- Update dependencies

## 3.6.5

- Update README

## 5.6.4

- Fix Windows initial page format

## 5.6.3

- Fix Windows string encoding
- Fix Windows print margins
- Fix macOS printing

## 5.6.2

- Update Linux and Windows pdfium libraries to 4706
- Remove extra scroll bars on desktop [Jonathan Salmon]

## 5.6.1

- Allow host app to override pdfium version [Jon Salmon]

## 5.6.0

- Update Google fonts
- Fix typo in README
- Fix iOS build warning
- Fix pdfium memory leak
- Fix error while loading shared libraries on Linux
- Update pdfium library to 4627
- Apply Flutter 2.5 coding style
- Add WidgetWraper.fromWidget()
- Allow overriding defaultCache

## 5.5.0

- Add custom loading widget to PdfPreview widget

## 5.4.3

- Update Pdfium libraries

## 5.4.2

- Use proper print dialog on Firefox
- Mitigate Safari 14.1.1 print() bug

## 5.4.1

- Always use HTTPS to download Google Fonts

## 5.4.0

- Add Google Fonts support

## 5.3.0

- Fix raster crash on all OS.
- Improve PdfPreview widget
- Fix Linux build on Debian 9
- Added a boolean toggle to show/hide debug switch
- Fix iOS build when not using use_framework!
- Fix WidgetWraper

## 5.2.1

- Fix Linux build

## 5.2.0

- Improve Android page format detection [Deepak]
- Add previewPageMargin and padding parameters [Deepak]
- Fix Scrollbar positionning and default margins
- Add shouldRepaint parameter
- Fix icon colors
- Fix Windows build
- Fix lint warnings

## 5.1.0

- Fix PdfPreview timer dispose [wwl901215]
- Remove unnecessary \_raster call in PdfPreview [yaymalaga]
- Added subject, body and email parameters in sharePdf [Deepak]
- Subject, body and emails parameter to pdf preview [Deepak]

## 5.0.4

- Improve console error reporting

## 5.0.3

- Fix RichText annotations
- Fix rotated pages display on iOS and macOS

## 5.0.2

- Fix iOS/macOS release build not working
- Fix some linting issues
- Fix Web print

## 5.0.1

- Update dependencies

## 5.0.0

- Add imageFromAssetBundle and networkImage
- Add Page orientation on PdfPreview
- Improve PrintJob object
- Implement dynamic layout on iOS and macOS
- Review directPrint internals

## 5.0.0-nullsafety.1

- Fix PdfPreview default locale

## 5.0.0-nullsafety.0

- Remove useless files
- Add WidgetWraper as an ImageProvider insead of wrapWidget()
- Opt-In null-safety

## 4.0.0

- Remove deprecated methods
- Document.save() now returns a Future
- Implement pan and zoom on PdfPreview widget
- Improve orientation handling
- Improve directPrint
- Remove the windows DLL
- Add Linux platform

## 3.7.2

- Fix Printing on WEB
- Fix raster pages on Android and Web

## 3.7.1

- Fix Pdf Raster on WEB
- Fix Windows memory leaks
- Implement missing Windows features

## 3.7.0

- Add beta support for Windows Desktop

## 3.6.4

- Remove useless android dependencies, reduces the final apk file size.

## 3.6.3

- Fix Android compilation issues

## 3.6.2

- Added theme color to dropdown item in pageFormat selector in page preview

## 3.6.1

- Update the example to use PdfPreview
- Add missing `await`s

## 3.6.0

- Added pdfFileName prop to PdfPreview Widget [Marcos Rodriguez]
- Fix PdfPreview unhandled exception when popped [computib]
- Allow to disable actions in PdfPreview [Nicolas Lopez]

## 3.5.0

- Add decoration options to the PdfPreview Widget [Marcos Rodriguez]
- Allow building for Android SDK 16
- Fix font scaling in convertHtml()

## 3.4.0

- Add PdfPreview Widget
- Implement Printing.raster() on Flutter Web
- Fix Swift 5 deprecated function
- Improve code documentation

## 3.3.1

- Remove width and height parameters from wrapWidget helper

## 3.3.0

- Add wrapWidget helper
- Add integration tests for wrapWidget

## 3.2.1

- Add meta and image dependencies

## 3.2.0

- Update README
- Remove deprecated API
- Use plugin_platform_interface
- Fix inconsistent API
- Add Unit tests
- Update example tab
- Uniformize examples
- Optimize memory footprint
- Add PdfRaster.asImage()

## 3.1.0

- Migrate to the new Android plugins APIs
- Fix Android app freeze

## 3.0.2

- Add Raster PDF to Image

## 3.0.1

- Add a link to the Web example

## 3.0.0

Breaking change: this version is only compatible with flutter >= 1.12

- Simplify iOS code
- Improve native code
- Add Printing.info()
- Use PageTheme in example
- Save shared pdf in the cache on Android
- Implement macOS embedding support
- Implement Flutter Web support

## 2.1.9

- Add Markdown example
- Update printing example
- Change the channel name
- Add Builder widget
- Improve Android registration

## 2.1.8

- Revert "Update plugin platforms" (Flutter 1.9.1)

## 2.1.7

- Add iOS Direct Print
- Fix iOS 13 bug

## 2.1.6

- Add QrCode to example
- Cancel print job in case of layout error

## 2.1.5

- Add printing completion

## 2.1.4

- Update example to show saved documents on iOS Files app
- Fix Html to Pdf paper size on iOS

## 2.1.3

- Update Pdf dependency

## 2.1.2

- Update Flutter and Dart dependency

## 2.1.0

- Add HTML to pdf platform conversion
- Fix issue with flutter 1.6.2+

## 2.0.4

- Update Readme

## 2.0.3

- Add file save and view to the example application
- Convert print screen example to Widgets
- Deprecate the document argument in Printing.sharePdf()

## 2.0.2

- Fix example application

## 2.0.1

- Fix Replace FlutterErrorDetails to be compatible with Dart 2.3.0

## 2.0.0

- Breaking change: Switch libraries to AndroidX
- Add Page information to PdfDoc object

## 1.3.5

- Restore compatibility with Flutter 1.0.0
- Update code to Dart 2.1.0
- Depends on pdf 1.3.3

## 1.3.4

- Fix iOS build with Swift
- Add installation instructions in the Readme
- Follow Flutter debug painting settings

## 1.3.3

- Fix dart lint warnings
- Add documentation
- Add a filename parameter for sharing
- Convert Objective-C code to Swift
- Update Readme

## 1.3.2

- Fix iOS printing issues

## 1.3.1

- Fix Pana linting notices

## 1.3.0

- Add a Flutter like Widget system

## 1.2.0

- Fix compileSdkVersion to match AppCompat
- Change license to Apache 2.0
- Implement asynchronous printing driven by the OS

## 1.1.0

- Rename classes to satisfy Dart conventions
- Remove useless new and const keywords
- Changed AppCompat dependency to 26.1.0

## 1.0.6

- Add screenshot example

## 1.0.5

- Fix printing from pdf document

## 1.0.4

- Update example for pdf 1.0.5
- Add Contributing

## 1.0.3

- Update source formatting
- Update README

## 1.0.2

- Add License file
- Updated homepage

## 1.0.1

- Fixed SDK version

## 1.0.0

- Initial release.
