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

#ifndef PRINTING_PLUGIN_PRINT_JOB_H_
#define PRINTING_PLUGIN_PRINT_JOB_H_

#include <flutter/standard_method_codec.h>

#include <windows.h>

#include <map>
#include <memory>
#include <sstream>
#include <vector>

namespace nfet {

class Printing;

struct Printer {
  const std::string name;
  const std::string url;
  const std::string model;
  const std::string location;
  const std::string comment;
  const bool default;
  const bool available;

  Printer(const std::string& name,
          const std::string& url,
          const std::string& model,
          const std::string& location,
          const std::string& comment,
          bool default,
          bool available)
      : name(name),
        url(url),
        model(model),
        location(location),
        comment(comment),
        default(default),
        available(available) {}
};

struct Paper {
  const std::string id;
  const std::string name;
  // In points, as reported by the printer driver
  const double width;
  const double height;

  Paper(const std::string& id,
        const std::string& name,
        double width,
        double height)
      : id(id), name(name), width(width), height(height) {}
};

class PrintJob {
 private:
  Printing* printing;
  int index;
  HGLOBAL hDevMode = nullptr;
  HGLOBAL hDevNames = nullptr;
  HDC hDC = nullptr;
  std::string documentName;
  std::wstring printerName;
  // Port chosen in the print dialog; empty for direct printing.
  std::wstring outputPort;
  std::wstring outputFile;
  // Owner of the print dialog, kept for the "print to file" dialog that
  // follows it.
  HWND ownerWindow = nullptr;
  bool explicitOwnerWindow = false;

  void sendLayout();

 public:
  PrintJob(Printing* printing, int index);

  int id() { return index; }

  std::vector<Printer> listPrinters();

  std::vector<Paper> listPaperSizes(const std::string& printer);

  bool printPdf(const std::string& name,
                std::string printer,
                double width,
                double height,
                bool usePrinterSettings,
                bool windowsModernDialog,
                HWND owner = nullptr,
                bool explicitOwner = false,
                const std::string& paper = "");

  // Print thread. Extension of the file the driver would ask for, or empty
  // when the job goes to a device.
  std::wstring outputFileExtension();

  // Platform thread. Returns false when the user cancels.
  bool askOutputFile(const std::wstring& extension);

  void writeJob(std::vector<uint8_t> data);

  void cancelJob(const std::string& error);

  bool sharePdf(std::vector<uint8_t> data, const std::string& name);

  void pickPrinter(void* result);

  void rasterPdf(std::vector<uint8_t> data,
                 std::vector<int> pages,
                 double scale);

  std::map<std::string, bool> printingInfo();
};

}  // namespace nfet

#endif  // PRINTING_PLUGIN_PRINT_JOB_H_
