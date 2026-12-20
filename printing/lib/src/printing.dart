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

import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';

import 'callback.dart';
import 'interface.dart';
import 'output_type.dart';
import 'printer.dart';
import 'printer_paper.dart';
import 'printing_info.dart';
import 'raster.dart';

/// Flutter pdf printing library
mixin Printing {
  /// Prints a Pdf document to a local printer using the platform UI
  /// the Pdf document is re-built in a [LayoutCallback] each time the
  /// user changes a setting like the page format or orientation.
  ///
  /// returns a future with a `bool` set to true if the document is printed
  /// and false if it is canceled.
  /// throws an exception in case of error
  ///
  /// Set [usePrinterSettings] to true to use the configuration defined by
  /// the printer. May not work for all the printers and can depend on the
  /// drivers. (Supported platforms: Windows)
  ///
  /// On Windows, with [usePrinterSettings] false, the print dialog opens on
  /// the default printer with its paper that has the size of [format], in
  /// either orientation. The classic dialog otherwise starts with the standard
  /// Windows paper of that size, such as A5, and selects the paper with the
  /// size of [format] when the user picks another printer. The modern dialog
  /// ([windowsModernDialog]) only starts with the paper when the default
  /// printer has it, and keeps the paper of the printer when the user picks
  /// another one. Papers of photo printers are often reported a few
  /// millimeters larger than their nominal size; pass the
  /// [PrinterPaper.format] of such a paper as [format].
  ///
  /// Set [outputType] to [OutputType.generic] to use the default printing
  /// system, or [OutputType.photos] to use the photo printing system.
  /// (Supported platforms: iOS)
  ///
  /// Use [customPrintPaper] to force the printer to use a custom paper size.
  /// Use value `true` to use [format] as custom paper size, when the printer
  /// driver will not allows the user to use papers which are actually supported by the printer.
  /// (Supported platforms: iOS)
  ///
  /// On iOS, when [dynamicLayout] is true, the print dialog waits on the main
  /// thread for [onLayout] after the user changes the paper size. [onLayout]
  /// must not await a plugin that handles its method calls on the main thread
  /// there, or the dialog stops responding: load such data before calling
  /// [layoutPdf].
  static Future<bool> layoutPdf({
    required LayoutCallback onLayout,
    String name = 'Document',
    PdfPageFormat format = PdfPageFormat.standard,
    bool dynamicLayout = true,
    bool usePrinterSettings = false,
    OutputType outputType = OutputType.generic,
    bool forceCustomPrintPaper = false,
    bool windowsModernDialog = false,
    int? windowHandle,
    int? viewId,
  }) {
    if (windowHandle == null && viewId == null) {
      return PrintingPlatform.instance.layoutPdf(
        null,
        onLayout,
        name,
        format,
        dynamicLayout,
        usePrinterSettings,
        outputType,
        forceCustomPrintPaper,
        windowsModernDialog,
        null,
      );
    }
    return PrintingPlatform.instance.layoutPdfForWindow(
      null,
      onLayout,
      name,
      format,
      dynamicLayout,
      usePrinterSettings,
      outputType,
      forceCustomPrintPaper,
      windowsModernDialog,
      null,
      windowHandle: windowHandle,
      viewId: viewId,
    );
  }

  /// Enumerate the available printers on the system.
  ///
  /// This is not supported on all platforms. Check the result of [info] to
  /// find at runtime if this feature is available or not.
  static Future<List<Printer>> listPrinters() {
    return PrintingPlatform.instance.listPrinters();
  }

  /// Enumerate the paper sizes the driver of [printer] supports.
  ///
  /// Pass one of them to [directPrintPdf] to print on that paper. The list is
  /// empty when the printer is not available. Asking the driver can take a
  /// while, for example for a network printer.
  ///
  /// This is not supported on all platforms. Check
  /// [PrintingInfo.canListPaperSizes] of [info] to find at runtime if this
  /// feature is available or not. (Supported platforms: Windows)
  static Future<List<PrinterPaper>> listPaperSizes(Printer printer) {
    return PrintingPlatform.instance.listPaperSizes(printer);
  }

  /// Opens the native printer picker interface, and returns the URL of the
  /// selected printer.
  ///
  /// This is not supported on all platforms. Check the result of [info] to
  /// find at runtime if this feature is available or not.
  static Future<Printer?> pickPrinter({
    required BuildContext context,
    Rect? bounds,
    String? title,
  }) async {
    final printingInfo = await info();

    if (printingInfo.canListPrinters) {
      final printers = await listPrinters();
      printers.sort((a, b) {
        if (a.isDefault) {
          return -1;
        }
        if (b.isDefault) {
          return 1;
        }
        return a.name.compareTo(b.name);
      });

      if (!context.mounted) {
        return null;
      }

      return await showDialog<Printer>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text(title ?? 'Select Printer'),
          children: [
            for (final printer in printers)
              if (printer.isAvailable)
                SimpleDialogOption(
                  onPressed: () => Navigator.of(context).pop(printer),
                  child: Text(
                    printer.name,
                    style: TextStyle(
                      fontStyle: printer.isDefault
                          ? FontStyle.italic
                          : FontStyle.normal,
                    ),
                  ),
                ),
          ],
        ),
      );
    }

    bounds ??= Rect.fromCircle(center: Offset.zero, radius: 10);

    return await PrintingPlatform.instance.pickPrinter(bounds);
  }

  /// Prints a Pdf document to a specific local printer with no UI
  ///
  /// returns a future with a `bool` set to true if the document is printed
  /// and false if it is canceled.
  /// throws an exception in case of error
  ///
  /// This is not supported on all platforms. Check the result of [info] to
  /// find at runtime if this feature is available or not.
  ///
  /// Set [usePrinterSettings] to true to use the configuration defined by
  /// the printer. May not work for all the printers and can depend on the
  /// drivers. (Supported platforms: Windows)
  ///
  /// Set [outputType] to [OutputType.generic] to use the default printing
  /// system, or [OutputType.photos] to use the photo printing system.
  /// (Supported platforms: iOS)
  ///
  /// Use [customPrintPaper] to force the printer to use a custom paper size.
  /// Use value `true` to use [format] as custom paper size, when the printer
  /// driver will not allows the user to use papers which are actually supported by the printer.
  /// (Supported platforms: iOS)
  ///
  /// Set [paper] to one of the papers returned by [listPaperSizes] for
  /// [printer] to print on that paper. The other settings of the printer
  /// driver, such as borderless printing, are kept as they are configured for
  /// the printer, regardless of [usePrinterSettings]. The page orientation
  /// follows [format]. (Supported platforms: Windows)
  ///
  /// Without [paper] and with [usePrinterSettings] set to false, the paper of
  /// the printer that has the size of [format] is used. When several papers
  /// have that size, such as a paper with and without border, the first one
  /// is used; set [paper] to choose. (Supported platforms: Windows)
  static FutureOr<bool> directPrintPdf({
    required Printer printer,
    required LayoutCallback onLayout,
    String name = 'Document',
    PdfPageFormat format = PdfPageFormat.standard,
    bool dynamicLayout = true,
    bool usePrinterSettings = false,
    OutputType outputType = OutputType.generic,
    bool forceCustomPrintPaper = false,
    bool windowsModernDialog = false,
    int? windowHandle,
    int? viewId,
    PrinterPaper? paper,
  }) {
    if (windowHandle == null && viewId == null) {
      return PrintingPlatform.instance.layoutPdf(
        printer,
        onLayout,
        name,
        format,
        dynamicLayout,
        usePrinterSettings,
        outputType,
        forceCustomPrintPaper,
        windowsModernDialog,
        paper,
      );
    }
    return PrintingPlatform.instance.layoutPdfForWindow(
      printer,
      onLayout,
      name,
      format,
      dynamicLayout,
      usePrinterSettings,
      outputType,
      forceCustomPrintPaper,
      windowsModernDialog,
      paper,
      windowHandle: windowHandle,
      viewId: viewId,
    );
  }

  /// Displays a platform popup to share the Pdf document to another application.
  ///
  /// [subject] will be the email subject if selected application is email.
  ///
  /// [body] will be the extra text that can be shared along with the Pdf document.
  /// For email application [body] will be the email body text.
  ///
  /// [emails] will be the list of emails to which you want to share the Pdf document.
  /// If the selected application is email application then the these [emails] will be
  /// filled in the to address.
  ///
  /// [subject] and [body] will only work for Android and iOS platforms.
  /// [emails] will only work for Android Platform.
  static Future<bool> sharePdf({
    required Uint8List bytes,
    String filename = 'document.pdf',
    Rect? bounds,
    String? subject,
    String? body,
    List<String>? emails,
    int? viewId,
  }) {
    bounds ??= Rect.fromCircle(center: Offset.zero, radius: 10);

    if (viewId != null) {
      return PrintingPlatform.instance.sharePdfForWindow(
        bytes,
        filename,
        bounds,
        subject,
        body,
        emails,
        viewId: viewId,
      );
    }
    return PrintingPlatform.instance.sharePdf(
      bytes,
      filename,
      bounds,
      subject,
      body,
      emails,
    );
  }

  /// Convert an html document to a pdf data
  ///
  /// This is not supported on all platforms. Check the result of [info] to
  /// find at runtime if this feature is available or not.
  @Deprecated('Please use another method to create your PDF document')
  static Future<Uint8List> convertHtml({
    required String html,
    String? baseUrl,
    PdfPageFormat format = PdfPageFormat.standard,
  }) {
    return PrintingPlatform.instance.convertHtml(html, baseUrl, format);
  }

  /// Returns a [PrintingInfo] object representing the capabilities
  /// supported for the current platform
  static Future<PrintingInfo> info() {
    return PrintingPlatform.instance.info();
  }

  /// Convert a PDF to a list of images.
  /// ```dart
  /// await for (final page in Printing.raster(content)) {
  ///   final image = page.asImage();
  /// }
  /// ```
  ///
  /// This is not supported on all platforms. Check the result of [info] to
  /// find at runtime if this feature is available or not.
  static Stream<PdfRaster> raster(
    Uint8List document, {
    List<int>? pages,
    double dpi = PdfPageFormat.inch,
  }) {
    assert(dpi > 0);

    return PrintingPlatform.instance.raster(document, pages, dpi);
  }
}
