/*
 * Copyright (C) 2017, David PHAM-VAN <dev.nfet.net@gmail.com>
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include "print_job.h"
#include "printing.h"

#include <dlgs.h>
#include <fpdfview.h>
#include <objbase.h>
#include <shlobj.h>
#include <shlwapi.h>
#include <tchar.h>
#include <algorithm>
#include <cmath>
#include <codecvt>
#include <fstream>
#include <iterator>
#include <numeric>

namespace nfet {

const auto pdfDpi = 72;

std::string toUtf8(std::wstring wstr) {
  int cbMultiByte = WideCharToMultiByte(CP_UTF8, 0, wstr.c_str(), -1, nullptr,
                                        0, nullptr, nullptr);
  LPSTR lpMultiByteStr = (LPSTR)malloc(cbMultiByte);
  cbMultiByte =
      WideCharToMultiByte(CP_UTF8, 0, wstr.c_str(), -1, lpMultiByteStr,
                          cbMultiByte, nullptr, nullptr);
  std::string ret = lpMultiByteStr;
  free(lpMultiByteStr);
  return ret;
}

std::string toUtf8(TCHAR* tstr) {
#ifndef UNICODE
#error "Non unicode build not supported"
#endif

  if (!tstr) {
    return std::string{};
  }

  return toUtf8(std::wstring{tstr});
}

std::wstring fromUtf8(std::string str) {
  auto len = MultiByteToWideChar(CP_UTF8, 0, str.c_str(),
                                 static_cast<int>(str.length()), nullptr, 0);
  if (len <= 0) {
    return L"";
  }

  auto wstr = std::wstring{};
  wstr.resize(len);
  MultiByteToWideChar(CP_UTF8, 0, str.c_str(), static_cast<int>(str.length()),
                      &wstr[0], len);

  return wstr;
}

PrintJob::PrintJob(Printing* printing, int index)
    : printing{printing}, index{index} {}

static DEVMODE* createDevMode(double width,
                              double height,
                              std::size_t dmExtra) {
  std::size_t dmSize = sizeof(DEVMODE);
  auto dm = static_cast<DEVMODE*>(GlobalAlloc(0, dmSize + dmExtra));
  ZeroMemory(dm, dmSize + dmExtra);
  dm->dmSize = (WORD)dmSize;
  dm->dmDriverExtra = (WORD)dmExtra;
  dm->dmFields = DM_ORIENTATION | DM_PAPERSIZE | DM_PAPERLENGTH | DM_PAPERWIDTH;
  dm->dmPaperSize = 0;
  if (width > height) {
    dm->dmOrientation = DMORIENT_LANDSCAPE;
    dm->dmPaperWidth = static_cast<short>(round(height * 254 / pdfDpi));
    dm->dmPaperLength = static_cast<short>(round(width * 254 / pdfDpi));
  } else {
    dm->dmOrientation = DMORIENT_PORTRAIT;
    dm->dmPaperWidth = static_cast<short>(round(width * 254 / pdfDpi));
    dm->dmPaperLength = static_cast<short>(round(height * 254 / pdfDpi));
  }
  return dm;
}

// A paper name takes up to 64 characters, which are not always terminated or
// padded with null characters.
const auto paperNameLength = 64;

// The paper that has the size of the page, in either orientation.
static const Paper* findPaper(const std::vector<Paper>& papers,
                              double width,
                              double height) {
  const auto tolerance = pdfDpi / 25.4;  // 1 mm
  for (const auto& paper : papers) {
    if ((fabs(paper.width - width) < tolerance &&
         fabs(paper.height - height) < tolerance) ||
        (fabs(paper.width - height) < tolerance &&
         fabs(paper.height - width) < tolerance)) {
      return &paper;
    }
  }
  return nullptr;
}

// Whether a page of width by height is turned on paper.
static bool isLandscapeOn(const Paper& paper, double width, double height) {
  return (width > height) != (paper.width > paper.height);
}

// Selects paper in dm instead of a custom paper size.
static void selectPaper(DEVMODE* dm,
                        const Paper& paper,
                        double width,
                        double height) {
  dm->dmFields = DM_ORIENTATION | DM_PAPERSIZE;
  dm->dmPaperSize = static_cast<short>(std::stoi(paper.id));
  dm->dmOrientation = isLandscapeOn(paper, width, height) ? DMORIENT_LANDSCAPE
                                                          : DMORIENT_PORTRAIT;
}

// The printer the print dialogs open with, or an empty string when there is
// none.
static std::string defaultPrinter() {
  DWORD size = 0;
  GetDefaultPrinter(nullptr, &size);
  if (size == 0) {
    return std::string{};
  }

  auto name = std::wstring(size, L'\0');
  if (!GetDefaultPrinter(&name[0], &size)) {
    return std::string{};
  }
  return toUtf8(name.c_str());
}

// The standard papers of Windows, from the built-in forms of the print
// server. Built-in forms are listed in the order of their paper ids
// (DMPAPER_LETTER is the first), which hold on every printer. Empty when the
// forms cannot be read.
static std::vector<Paper> standardPapers() {
  auto papers = std::vector<Paper>{};
  HANDLE server = nullptr;
  if (!OpenPrinter(nullptr, &server, nullptr)) {
    return papers;
  }

  DWORD needed = 0;
  DWORD returned = 0;
  EnumForms(server, 1, nullptr, 0, &needed, &returned);
  auto buffer = std::vector<BYTE>(needed);
  if (needed > 0 &&
      EnumForms(server, 1, buffer.data(), needed, &needed, &returned)) {
    auto forms = reinterpret_cast<FORM_INFO_1*>(buffer.data());
    for (DWORD i = 0; i < returned; i++) {
      if (forms[i].Flags != FORM_BUILTIN) {
        continue;
      }
      // Sizes are in thousandths of a millimeter.
      papers.push_back(Paper{std::to_string(i + 1), toUtf8(forms[i].pName),
                             forms[i].Size.cx * pdfDpi / 25400.0,
                             forms[i].Size.cy * pdfDpi / 25400.0});
    }
  }

  ClosePrinter(server);
  return papers;
}

// The page the classic print dialog keeps a paper for.
struct DialogPage {
  PrintJob* job;
  double width;
  double height;
};

const auto dialogPageProperty = L"nfet.printing.DialogPage";
const UINT matchPaperMessage = WM_APP + 1;

// The text of the selected item of combo box id in dialog.
static std::wstring selectedText(HWND dialog, int id) {
  auto combo = GetDlgItem(dialog, id);
  auto index = SendMessage(combo, CB_GETCURSEL, 0, 0);
  if (index == CB_ERR) {
    return std::wstring{};
  }
  auto length = SendMessage(combo, CB_GETLBTEXTLEN, index, 0);
  if (length == CB_ERR) {
    return std::wstring{};
  }
  auto text = std::wstring(length + 1, L'\0');
  SendMessage(combo, CB_GETLBTEXT, index, reinterpret_cast<LPARAM>(&text[0]));
  text.resize(length);
  return text;
}

// Selects the paper of the selected printer that has the size of the page, as
// a paper the dialog started with is lost when the new printer does not know
// its id.
static void matchPaper(HWND dialog) {
  auto page = static_cast<DialogPage*>(GetProp(dialog, dialogPageProperty));
  auto printer = selectedText(dialog, cmb1);
  if (!page || printer.empty()) {
    return;
  }

  auto papers = page->job->listPaperSizes(toUtf8(printer.c_str()));
  auto known = findPaper(papers, page->width, page->height);
  if (!known) {
    return;
  }

  // The dialog lists the papers of the printer by their name.
  auto sizes = GetDlgItem(dialog, cmb2);
  auto index =
      SendMessage(sizes, CB_FINDSTRINGEXACT, static_cast<WPARAM>(-1),
                  reinterpret_cast<LPARAM>(fromUtf8(known->name).c_str()));
  if (index == CB_ERR) {
    return;
  }

  // Notify the dialog as if the user made the selection, so it updates the
  // settings it returns.
  SendMessage(sizes, CB_SETCURSEL, index, 0);
  SendMessage(dialog, WM_COMMAND, MAKEWPARAM(cmb2, CBN_SELCHANGE),
              reinterpret_cast<LPARAM>(sizes));
  auto orientation =
      isLandscapeOn(*known, page->width, page->height) ? rad2 : rad1;
  SendMessage(GetDlgItem(dialog, orientation), BM_CLICK, 0, 0);
}

static UINT_PTR CALLBACK printSetupHook(HWND dialog,
                                        UINT message,
                                        WPARAM wParam,
                                        LPARAM lParam) {
  switch (message) {
    case WM_INITDIALOG:
      SetProp(dialog, dialogPageProperty,
              reinterpret_cast<HANDLE>(
                  reinterpret_cast<PRINTDLG*>(lParam)->lCustData));
      // Lets the dialog set the focus.
      return TRUE;
    case WM_COMMAND:
      if (LOWORD(wParam) == cmb1 && HIWORD(wParam) == CBN_SELCHANGE) {
        // The dialog lists the papers of the new printer once it has handled
        // this message.
        PostMessage(dialog, matchPaperMessage, 0, 0);
      }
      break;
    case matchPaperMessage:
      matchPaper(dialog);
      return TRUE;
    case WM_DESTROY:
      RemoveProp(dialog, dialogPageProperty);
      break;
  }
  return FALSE;
}

// The default settings of the printer driver with paperId selected. Starting
// from the defaults keeps the settings that are specific to the driver, such as
// borderless printing. Returns nullptr and sets error when the printer cannot
// be opened or the driver does not accept the paper.
static DEVMODE* devModeForPaper(const std::string& printer,
                                short paperId,
                                bool landscape,
                                std::string& error) {
  auto name = fromUtf8(printer);
  auto device = const_cast<LPWSTR>(name.c_str());
  HANDLE hPrinter = nullptr;
  if (!OpenPrinter(device, &hPrinter, nullptr)) {
    error = "Unable to open printer " + printer;
    return nullptr;
  }

  DEVMODE* dm = nullptr;
  auto size =
      DocumentProperties(nullptr, hPrinter, device, nullptr, nullptr, 0);
  if (size > 0) {
    dm = static_cast<DEVMODE*>(GlobalAlloc(GMEM_FIXED, size));
  }

  if (!dm || DocumentProperties(nullptr, hPrinter, device, dm, nullptr,
                                DM_OUT_BUFFER) != IDOK) {
    error = "Unable to read the settings of printer " + printer;
  } else {
    dm->dmFields |= DM_PAPERSIZE | DM_ORIENTATION;
    dm->dmFields &= ~(DM_PAPERLENGTH | DM_PAPERWIDTH);
    dm->dmPaperSize = paperId;
    dm->dmOrientation = landscape ? DMORIENT_LANDSCAPE : DMORIENT_PORTRAIT;

    // Let the driver validate the paper and update its own settings to match.
    // A driver can also replace a paper it does not accept by another one.
    if (DocumentProperties(nullptr, hPrinter, device, dm, dm,
                           DM_IN_BUFFER | DM_OUT_BUFFER) != IDOK) {
      error = "The printer driver rejected paper " + std::to_string(paperId);
    } else if (dm->dmPaperSize != paperId) {
      error = "The printer driver replaced paper " + std::to_string(paperId) +
              " by paper " + std::to_string(dm->dmPaperSize);
    }
  }

  if (!error.empty() && dm) {
    GlobalFree(dm);
    dm = nullptr;
  }

  ClosePrinter(hPrinter);
  return dm;
}

bool PrintJob::printPdf(const std::string& name,
                        std::string printer,
                        double width,
                        double height,
                        bool usePrinterSettings,
                        bool windowsModernDialog,
                        HWND requestedOwner,
                        bool explicitOwner,
                        const std::string& paper) {
  documentName = name;

  explicitOwnerWindow = explicitOwner;
  auto owner = explicitOwner ? requestedOwner : printing->getWindow();
  DWORD ownerProcess = 0;
  if (explicitOwner)
    GetWindowThreadProcessId(owner, &ownerProcess);
  if (explicitOwner && (!IsWindow(owner) || !IsWindowVisible(owner) ||
                        ownerProcess != GetCurrentProcessId())) {
    printing->onCompleted(this, false, "");
    return false;
  }
  ownerWindow = owner;

  if (printer.empty()) {
    // nullptr uses the default driver config.
    auto dm = usePrinterSettings ? nullptr : createDevMode(width, height, 0);
    // The printer dm was made for, for the modern dialog.
    auto dmPrinter = std::wstring{};
    if (dm) {
      // The dialogs open with the default printer. Many drivers ignore a custom
      // paper size, so prefer a paper of that printer that has the size of the
      // page, or else the standard paper of Windows with that size. The classic
      // dialog keeps a standard paper when the user picks another printer, and
      // matches the paper of the new printer for the others.
      auto dialogPrinter = defaultPrinter();
      auto papers = listPaperSizes(dialogPrinter);
      auto standard = standardPapers();
      auto known = findPaper(papers, width, height);
      auto isStandard = !known;
      if (isStandard) {
        known = findPaper(standard, width, height);
      }
      if (known) {
        selectPaper(dm, *known, width, height);
        if (isStandard) {
          // Drivers can also select a standard paper by its form name.
          wcsncpy_s(dm->dmFormName, CCHFORMNAME, fromUtf8(known->name).c_str(),
                    _TRUNCATE);
          dm->dmFields |= DM_FORMNAME;
        }

        // The modern dialog only takes the paper from the complete settings of
        // a driver together with the name of their printer, so start from
        // those of the driver, as for a paper of directPrintPdf.
        auto error = std::string{};
        auto driverDm =
            windowsModernDialog
                ? devModeForPaper(dialogPrinter,
                                  static_cast<short>(std::stoi(known->id)),
                                  isLandscapeOn(*known, width, height), error)
                : nullptr;
        if (driverDm) {
          GlobalFree(dm);
          dm = driverDm;
          dmPrinter = fromUtf8(dialogPrinter);
        }
      }
    }

    if (windowsModernDialog) {
      // --- MODERN OPTION (PrintDlgEx) ---
      PRINTDLGEX pdx = {0};
      pdx.lStructSize = sizeof(PRINTDLGEX);
      pdx.hwndOwner = owner ? owner : GetActiveWindow();
      pdx.hDevMode = dm;
      dm = nullptr;  // dialog takes ownership; may replace with new alloc
      pdx.hDevNames = nullptr;
      if (!dmPrinter.empty()) {
        // Names the printer the settings were made for.
        auto offset = sizeof(DEVNAMES) / sizeof(wchar_t);
        auto chars = offset + dmPrinter.size() + 3;
        auto names = static_cast<DEVNAMES*>(
            GlobalAlloc(GMEM_FIXED | GMEM_ZEROINIT, chars * sizeof(wchar_t)));
        if (names) {
          auto strings = reinterpret_cast<wchar_t*>(names);
          names->wDriverOffset = static_cast<WORD>(offset + dmPrinter.size());
          names->wDeviceOffset = static_cast<WORD>(offset);
          names->wOutputOffset =
              static_cast<WORD>(offset + dmPrinter.size() + 1);
          wcscpy_s(strings + offset, dmPrinter.size() + 1, dmPrinter.c_str());
          pdx.hDevNames = names;
        }
      }
      pdx.hDC = nullptr;

      // Flags: Use PD_RETURNDC to get the context we need for PDFium
      pdx.Flags = PD_RETURNDC | PD_USEDEVMODECOPIESANDCOLLATE | PD_NOPAGENUMS |
                  PD_NOSELECTION;

      pdx.nStartPage = START_PAGE_GENERAL;
      pdx.nMaxPageRanges = 1;
      PRINTPAGERANGE ranges[1] = {{1, 1}};  // Required structure for PDX
      pdx.lpPageRanges = ranges;

      HRESULT hr = PrintDlgEx(&pdx);

      // Check if the user actually clicked "Print"
      if (hr == S_OK && pdx.dwResultAction == PD_RESULT_PRINT) {
        this->hDC = pdx.hDC;
        this->hDevMode = pdx.hDevMode;
        this->hDevNames = pdx.hDevNames;
        // success = true;
      } else {
        // User cancelled or error occurred — notify Dart so its future
        // completes.
        if (pdx.hDC)
          DeleteDC(pdx.hDC);
        if (pdx.hDevMode)
          GlobalFree(pdx.hDevMode);
        if (pdx.hDevNames)
          GlobalFree(pdx.hDevNames);
        printing->onCompleted(this, false, "");
        return false;
      }
    } else {
      // --- CLASSIC DEFAULT  ---
      PRINTDLG pd;
      ZeroMemory(&pd, sizeof(pd));
      pd.lStructSize = sizeof(pd);
      pd.hwndOwner = owner;
      pd.hDevMode = dm;
      pd.hDevNames = nullptr;
      pd.hDC = nullptr;
      pd.Flags = PD_USEDEVMODECOPIES | PD_RETURNDC | PD_PRINTSETUP |
                 PD_NOSELECTION | PD_NOPAGENUMS;
      // Outlives the dialog, which runs until PrintDlg returns.
      DialogPage page{this, width, height};
      if (!usePrinterSettings) {
        pd.Flags |= PD_ENABLESETUPHOOK;
        pd.lpfnSetupHook = printSetupHook;
        pd.lCustData = reinterpret_cast<LPARAM>(&page);
      }
      pd.nCopies = 1;
      pd.nFromPage = 0xFFFF;
      pd.nToPage = 0xFFFF;
      pd.nMinPage = 1;
      pd.nMaxPage = 0xFFFF;

      auto r = PrintDlg(&pd);

      if (r != 1) {
        printing->onCompleted(this, false, "");
        if (pd.hDC)
          DeleteDC(pd.hDC);
        if (pd.hDevNames)
          GlobalFree(pd.hDevNames);
        if (pd.hDevMode)
          GlobalFree(pd.hDevMode);
        return true;
      }

      hDC = pd.hDC;
      hDevMode = pd.hDevMode;
      hDevNames = pd.hDevNames;
    }
  } else {
    // DeviceCapabilities and CreateDC load the printer driver, which can take
    // seconds.
    printing->runOnWorker([this, printer, width, height, usePrinterSettings,
                           paper] {
      printerName = fromUtf8(printer);
      DEVMODE* dm = nullptr;
      if (!paper.empty()) {
        // A paper from listPaperSizes, with the other settings of the driver.
        auto papers = listPaperSizes(printer);
        if (papers.empty()) {
          printing->onCompleted(
              this, false, "Unable to list the papers of printer " + printer);
          delete this;
          return;
        }

        auto selected =
            std::find_if(papers.begin(), papers.end(),
                         [&paper](const Paper& p) { return p.id == paper; });
        if (selected == papers.end()) {
          printing->onCompleted(this, false,
                                "The printer has no paper with id " + paper);
          delete this;
          return;
        }

        auto error = std::string{};
        dm = devModeForPaper(printer,
                             static_cast<short>(std::stoi(selected->id)),
                             isLandscapeOn(*selected, width, height), error);
        if (!dm) {
          printing->onCompleted(this, false, error);
          delete this;
          return;
        }
      } else if (!usePrinterSettings) {
        // Returns -1 when the printer cannot be queried.
        std::size_t dmExtra = 0;
        auto extra =
            DeviceCapabilities(printerName.c_str(), NULL, DC_EXTRA, NULL, NULL);
        if (extra > 0) {
          dmExtra = static_cast<std::size_t>(extra);
        }
        dm = createDevMode(width, height, dmExtra);

        // Many drivers ignore a custom paper size, so prefer a paper of the
        // printer that has the size of the page.
        auto papers = listPaperSizes(printer);
        if (auto known = findPaper(papers, width, height)) {
          selectPaper(dm, *known, width, height);
        }
      }
      hDC = CreateDC(TEXT("WINSPOOL"), printerName.c_str(), nullptr, dm);
      if (!hDC) {
        if (dm) {
          GlobalFree(dm);
        }
        printing->onCompleted(this, false, "Unable to open printer " + printer);
        delete this;
        return;
      }
      hDevMode = dm;
      hDevNames = nullptr;
      printing->runOnPlatform([this] { sendLayout(); });
    });
    return true;
  }

  if (auto names = static_cast<DEVNAMES*>(GlobalLock(hDevNames))) {
    auto strings = reinterpret_cast<wchar_t*>(names);
    printerName = strings + names->wDeviceOffset;
    outputPort = strings + names->wOutputOffset;
    GlobalUnlock(hDevNames);
  }

  sendLayout();
  return true;
}

void PrintJob::sendLayout() {
  auto dpiX = static_cast<double>(GetDeviceCaps(hDC, LOGPIXELSX)) / pdfDpi;
  auto dpiY = static_cast<double>(GetDeviceCaps(hDC, LOGPIXELSY)) / pdfDpi;
  auto pageWidth =
      static_cast<double>(GetDeviceCaps(hDC, PHYSICALWIDTH)) / dpiX;
  auto pageHeight =
      static_cast<double>(GetDeviceCaps(hDC, PHYSICALHEIGHT)) / dpiY;
  // A DC whose driver reports no device metrics returns 0 here: the page
  // size would reach onLayout as NaN or infinity, and nothing could print.
  if (!(dpiX > 0) || !(dpiY > 0) || !(pageWidth > 0) || !(pageHeight > 0)) {
    printing->onCompleted(this, false, "Unable to read the printer page size");
    DeleteDC(hDC);
    GlobalFree(hDevNames);
    GlobalFree(hDevMode);
    delete this;
    return;
  }
  auto printableWidth = static_cast<double>(GetDeviceCaps(hDC, HORZRES)) / dpiX;
  auto printableHeight =
      static_cast<double>(GetDeviceCaps(hDC, VERTRES)) / dpiY;
  auto marginLeft =
      static_cast<double>(GetDeviceCaps(hDC, PHYSICALOFFSETX)) / dpiX;
  auto marginTop =
      static_cast<double>(GetDeviceCaps(hDC, PHYSICALOFFSETY)) / dpiY;
  auto marginRight = pageWidth - printableWidth - marginLeft;
  auto marginBottom = pageHeight - printableHeight - marginTop;

  printing->onLayout(this, pageWidth, pageHeight, marginLeft, marginTop,
                     marginRight, marginBottom);
}

std::vector<Printer> PrintJob::listPrinters() {
  LPTSTR defaultPrinter;
  DWORD size = 0;
  GetDefaultPrinter(nullptr, &size);

  defaultPrinter = static_cast<LPTSTR>(malloc(size * sizeof(TCHAR)));
  if (!GetDefaultPrinter(defaultPrinter, &size)) {
    size = 0;
  }

  auto printers = std::vector<Printer>{};
  DWORD needed = 0;
  DWORD returned = 0;
  const auto flags = PRINTER_ENUM_LOCAL | PRINTER_ENUM_CONNECTIONS;

  EnumPrinters(flags, nullptr, 2, nullptr, 0, &needed, &returned);

  auto buffer = (PRINTER_INFO_2*)malloc(needed);
  if (!buffer) {
    return printers;
  }

  auto result = EnumPrinters(flags, nullptr, 2, (LPBYTE)buffer, needed, &needed,
                             &returned);

  if (result == 0) {
    free(buffer);
    return printers;
  }

  for (DWORD i = 0; i < returned; i++) {
    printers.push_back(Printer{
        toUtf8(buffer[i].pPrinterName), toUtf8(buffer[i].pPrinterName),
        toUtf8(buffer[i].pDriverName), toUtf8(buffer[i].pLocation),
        toUtf8(buffer[i].pComment),
        size > 0 && _tcsncmp(buffer[i].pPrinterName, defaultPrinter, size) == 0,
        (buffer[i].Status &
         (PRINTER_STATUS_NOT_AVAILABLE | PRINTER_STATUS_ERROR |
          PRINTER_STATUS_OFFLINE | PRINTER_STATUS_PAUSED)) == 0});
  }

  free(buffer);
  free(defaultPrinter);
  return printers;
}

std::vector<Paper> PrintJob::listPaperSizes(const std::string& printer) {
  auto papers = std::vector<Paper>{};
  auto device = fromUtf8(printer);

  // The buffers are sized by the first call. DeviceCapabilities takes no
  // buffer size, so this relies on the driver reporting the same papers for
  // each call.
  auto count =
      DeviceCapabilities(device.c_str(), nullptr, DC_PAPERS, nullptr, nullptr);
  if (count <= 0) {
    return papers;
  }

  auto ids = std::vector<WORD>(count);
  auto names = std::vector<WCHAR>(count * paperNameLength);
  auto sizes = std::vector<POINT>(count);

  if (DeviceCapabilities(device.c_str(), nullptr, DC_PAPERS,
                         reinterpret_cast<LPWSTR>(ids.data()),
                         nullptr) != count ||
      DeviceCapabilities(device.c_str(), nullptr, DC_PAPERNAMES, names.data(),
                         nullptr) != count ||
      DeviceCapabilities(device.c_str(), nullptr, DC_PAPERSIZE,
                         reinterpret_cast<LPWSTR>(sizes.data()),
                         nullptr) != count) {
    return papers;
  }

  for (auto i = 0; i < count; i++) {
    // Sizes are in tenths of a millimeter. Some drivers list reserved papers
    // without a size.
    if (sizes[i].x <= 0 || sizes[i].y <= 0) {
      continue;
    }

    auto nameStart = names.data() + i * paperNameLength;
    auto paperName =
        std::wstring{nameStart, wcsnlen(nameStart, paperNameLength)};

    papers.push_back(Paper{std::to_string(ids[i]), toUtf8(paperName),
                           sizes[i].x * pdfDpi / 254.0,
                           sizes[i].y * pdfDpi / 254.0});
  }

  return papers;
}

void PrintJob::writeJob(std::vector<uint8_t> data) {
  const std::lock_guard<std::mutex> lock{Printing::pdfiumMutex};

  auto dpiX = static_cast<double>(GetDeviceCaps(hDC, LOGPIXELSX)) / pdfDpi;
  auto dpiY = static_cast<double>(GetDeviceCaps(hDC, LOGPIXELSY)) / pdfDpi;

  DOCINFO docInfo;

  ZeroMemory(&docInfo, sizeof(docInfo));
  docInfo.cbSize = sizeof(docInfo);

  auto docName = fromUtf8(documentName);
  docInfo.lpszDocName = docName.c_str();
  docInfo.lpszOutput = outputFile.empty() ? nullptr : outputFile.c_str();

  Printing::initLibrary();

  auto r = StartDoc(hDC, &docInfo);
  if (r <= 0) {
    auto error = GetLastError();
    cancelJob(error == ERROR_CANCELLED || error == ERROR_PRINT_CANCELLED
                  ? ""
                  : "Unable to start the print job");
    return;
  }

  auto doc = FPDF_LoadMemDocument64(data.data(), data.size(), nullptr);
  if (!doc) {
    // Returning here without calling onCompleted() leaves the Dart-side Future
    // pending forever. Abort the document StartDoc already opened so no
    // half-open job is left in the queue, release the handles like the success
    // path below does, and report the failure.
    AbortDoc(hDC);
    cancelJob("Cannot print a malformed PDF file");
    return;
  }

  auto pages = FPDF_GetPageCount(doc);
  auto marginLeft = GetDeviceCaps(hDC, PHYSICALOFFSETX);
  auto marginTop = GetDeviceCaps(hDC, PHYSICALOFFSETY);

  for (auto pageNum = 0; pageNum < pages; pageNum++) {
    StartPage(hDC);

    auto page = FPDF_LoadPage(doc, pageNum);
    if (!page) {
      EndPage(hDC);
      continue;
    }

    auto pdfWidth = FPDF_GetPageWidth(page);
    auto pdfHeight = FPDF_GetPageHeight(page);

    int bWidth = static_cast<int>(pdfWidth * dpiX);
    int bHeight = static_cast<int>(pdfHeight * dpiY);

    FPDF_RenderPage(hDC, page, -marginLeft, -marginTop, bWidth, bHeight, 0,
                    FPDF_ANNOT | FPDF_PRINTING);
    FPDF_ClosePage(page);
    r = EndPage(hDC);
  }

  FPDF_CloseDocument(doc);

  EndDoc(hDC);

  DeleteDC(hDC);
  GlobalFree(hDevNames);
  GlobalFree(hDevMode);

  printing->onCompleted(this, true, "");
}

void PrintJob::cancelJob(const std::string& error) {
  DeleteDC(hDC);
  GlobalFree(hDevNames);
  GlobalFree(hDevMode);
  printing->onCompleted(this, false, error);
}

// Ports on which StartDoc asks the user for a file name.
static bool isFilePort(const std::wstring& port) {
  return _wcsicmp(port.c_str(), L"PORTPROMPT:") == 0 ||
         _wcsicmp(port.c_str(), L"FILE:") == 0;
}

std::wstring PrintJob::outputFileExtension() {
  if (!outputPort.empty() && !isFilePort(outputPort)) {
    return L"";
  }

  auto port = outputPort;
  std::wstring driver;
  HANDLE hPrinter;
  if (OpenPrinter(printerName.data(), &hPrinter, nullptr)) {
    DWORD needed = 0;
    GetPrinter(hPrinter, 2, nullptr, 0, &needed);
    auto buffer = std::vector<BYTE>(needed);
    if (needed > 0 && GetPrinter(hPrinter, 2, buffer.data(), needed, &needed)) {
      auto info = reinterpret_cast<PRINTER_INFO_2*>(buffer.data());
      if (port.empty() && info->pPortName) {
        port = info->pPortName;
      }
      if (info->pDriverName) {
        driver = info->pDriverName;
        CharUpperBuff(driver.data(), static_cast<DWORD>(driver.size()));
      }
    }
    ClosePrinter(hPrinter);
  }

  if (!isFilePort(port)) {
    return L"";
  }
  if (driver.find(L"PDF") != std::wstring::npos) {
    return L"pdf";
  }
  if (driver.find(L"XPS") != std::wstring::npos) {
    return L"oxps";
  }
  return L"prn";
}

bool PrintJob::askOutputFile(const std::wstring& extension) {
  wchar_t file[MAX_PATH] = {};
  auto name = fromUtf8(documentName);
  for (auto& c : name) {
    if (wcschr(L"\\/:*?\"<>|", c)) {
      c = L'_';
    }
  }
  wcsncpy_s(file, name.c_str(), _TRUNCATE);

  auto pattern = L"*." + extension;
  auto filter =
      pattern + L'\0' + pattern + L'\0' + L"*.*" + L'\0' + L"*.*" + L'\0';

  OPENFILENAME ofn{};
  ofn.lStructSize = sizeof(ofn);
  // The window may have been deactivated, or closed, while the job was
  // spooling.
  if (explicitOwnerWindow &&
      (!IsWindow(ownerWindow) || !IsWindowVisible(ownerWindow))) {
    return false;
  }
  ofn.hwndOwner = IsWindow(ownerWindow) ? ownerWindow : printing->getWindow();
  ofn.lpstrFilter = filter.c_str();
  ofn.lpstrFile = file;
  ofn.nMaxFile = MAX_PATH;
  ofn.lpstrDefExt = extension.c_str();
  ofn.Flags =
      OFN_EXPLORER | OFN_OVERWRITEPROMPT | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;
  if (!GetSaveFileName(&ofn)) {
    return false;
  }

  outputFile = file;
  return true;
}

bool PrintJob::sharePdf(std::vector<uint8_t> data, const std::string& name) {
  TCHAR lpTempPathBuffer[MAX_PATH];

  auto ret = GetTempPath(MAX_PATH, lpTempPathBuffer);
  if (ret > MAX_PATH || (ret == 0)) {
    return false;
  }

  auto filename = fromUtf8(toUtf8(lpTempPathBuffer) + "\\" + name);

  auto output_file =
      std::basic_ofstream<uint8_t>{filename, std::ios::out | std::ios::binary};
  output_file.write(data.data(), data.size());
  output_file.close();

  SHELLEXECUTEINFO ShExecInfo;
  ShExecInfo.cbSize = sizeof(SHELLEXECUTEINFO);
  ShExecInfo.fMask = 0;
  ShExecInfo.hwnd = nullptr;
  ShExecInfo.lpVerb = TEXT("open");
  ShExecInfo.lpFile = filename.c_str();
  ShExecInfo.lpParameters = nullptr;
  ShExecInfo.lpDirectory = nullptr;
  ShExecInfo.nShow = SW_SHOWDEFAULT;
  ShExecInfo.hInstApp = nullptr;

  ret = ShellExecuteEx(&ShExecInfo);

  return ret == TRUE;
}

void PrintJob::pickPrinter(void* result) {}

void PrintJob::rasterPdf(std::vector<uint8_t> data,
                         std::vector<int> pages,
                         double scale) {
  Printing::initLibrary();
  const std::lock_guard<std::mutex> lock{Printing::pdfiumMutex};

  auto doc = FPDF_LoadMemDocument64(data.data(), data.size(), nullptr);
  if (!doc) {
    printing->onPageRasterEnd(this, "Cannot raster a malformed PDF file");
    return;
  }

  auto pageCount = FPDF_GetPageCount(doc);

  if (pages.size() == 0) {
    // Use all pages
    pages.resize(pageCount);
    std::iota(std::begin(pages), std::end(pages), 0);
  }

  for (auto n : pages) {
    if (n >= pageCount) {
      continue;
    }

    auto page = FPDF_LoadPage(doc, n);
    if (!page) {
      continue;
    }

    auto width = FPDF_GetPageWidth(page);
    auto height = FPDF_GetPageHeight(page);

    auto bWidth = static_cast<int>(width * scale);
    auto bHeight = static_cast<int>(height * scale);

    auto bitmap = FPDFBitmap_Create(bWidth, bHeight, 1);
    FPDFBitmap_FillRect(bitmap, 0, 0, bWidth, bHeight, 0x00ffffff);

    FPDF_RenderPageBitmap(bitmap, page, 0, 0, bWidth, bHeight, 0,
                          FPDF_ANNOT | FPDF_LCD_TEXT);

    uint8_t* p = static_cast<uint8_t*>(FPDFBitmap_GetBuffer(bitmap));
    auto stride = FPDFBitmap_GetStride(bitmap);
    size_t l = static_cast<size_t>(bHeight * stride);

    // BGRA to RGBA conversion
    for (auto y = 0; y < bHeight; y++) {
      auto offset = y * stride;
      for (auto x = 0; x < bWidth; x++) {
        auto t = p[offset];
        p[offset] = p[offset + 2];
        p[offset + 2] = t;
        offset += 4;
      }
    }

    printing->onPageRasterized(std::vector<uint8_t>{p, p + l}, bWidth, bHeight,
                               this);

    FPDFBitmap_Destroy(bitmap);
    FPDF_ClosePage(page);
  }

  FPDF_CloseDocument(doc);

  printing->onPageRasterEnd(this, "");
}

std::map<std::string, bool> PrintJob::printingInfo() {
  return std::map<std::string, bool>{
      {"directPrint", true},       {"dynamicLayout", true},
      {"canPrint", true},          {"canListPrinters", true},
      {"canListPaperSizes", true}, {"canShare", true},
      {"canRaster", true},
  };
}

}  // namespace nfet
