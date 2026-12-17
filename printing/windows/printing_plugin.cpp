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

#include "include/printing/printing_plugin.h"

// This must be included before many other Windows headers.
#include <windows.h>

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>

#include <map>
#include <memory>
#include <sstream>

#include "print_job.h"
#include "printing.h"

namespace nfet {

class PrintingPlugin : public flutter::Plugin {
 public:
  static void RegisterWithRegistrar(
      flutter::PluginRegistrarWindows* registrar) {
    auto channel =
        std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
            registrar->messenger(), "net.nfet.printing",
            &flutter::StandardMethodCodec::GetInstance());

    auto plugin =
        std::make_unique<PrintingPlugin>(std::move(channel), registrar);

    plugin->channel->SetMethodCallHandler(
        [plugin_pointer = plugin.get()](const auto& call, auto result) {
          plugin_pointer->HandleMethodCall(call, std::move(result));
        });

    registrar->AddPlugin(std::move(plugin));
  }

  PrintingPlugin(
      std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel,
      flutter::PluginRegistrarWindows* registrar)
      : channel{std::move(channel)}, printing{this->channel.get(), registrar} {}

  virtual ~PrintingPlugin() {}

 private:
  // Declared before printing so it outlives it.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel;
  Printing printing;

  // Called when a method is called on this plugin's channel from Dart.
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& method_call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
    if (method_call.method_name().compare("printPdf") == 0) {
      const auto* arguments =
          std::get_if<flutter::EncodableMap>(method_call.arguments());
      auto vName = arguments->find(flutter::EncodableValue("name"));
      auto name = vName != arguments->end() && !vName->second.IsNull()
                      ? std::get<std::string>(vName->second)
                      : std::string{"document"};
      auto vPrinter = arguments->find(flutter::EncodableValue("printer"));
      auto printer = vPrinter != arguments->end()
                         ? std::get<std::string>(vPrinter->second)
                         : std::string{};
      auto width = std::get<double>(
          arguments->find(flutter::EncodableValue("width"))->second);
      auto height = std::get<double>(
          arguments->find(flutter::EncodableValue("height"))->second);
      auto usePrinterSettings = std::get<bool>(
          arguments->find(flutter::EncodableValue("usePrinterSettings"))
              ->second);
      bool windowsModernDialog = false;
      auto it = arguments->find(flutter::EncodableValue("windowsModernDialog"));
      if (it != arguments->end() && !it->second.IsNull()) {
        windowsModernDialog = std::get<bool>(it->second);
      }
      auto vPaper = arguments->find(flutter::EncodableValue("paper"));
      auto paper = vPaper != arguments->end() && !vPaper->second.IsNull()
                       ? std::get<std::string>(vPaper->second)
                       : std::string{};
      auto vJob = arguments->find(flutter::EncodableValue("job"));
      auto jobNum = vJob != arguments->end() ? std::get<int>(vJob->second) : -1;
      auto job = new PrintJob{&printing, jobNum};
      auto vOwner = arguments->find(flutter::EncodableValue("windowHandle"));
      bool explicitOwner = vOwner != arguments->end();
      HWND owner = nullptr;
      if (explicitOwner) {
        const auto& value = vOwner->second;
        auto handle = std::holds_alternative<int64_t>(value)
                          ? std::get<int64_t>(value)
                          : static_cast<int64_t>(std::get<int32_t>(value));
        owner = reinterpret_cast<HWND>(handle);
      }
      auto res = job->printPdf(name, printer, width, height, usePrinterSettings,
                               windowsModernDialog, owner, explicitOwner,
                               paper);
      if (!res) {
        delete job;
      }
      result->Success(flutter::EncodableValue(res ? 1 : 0));
    } else if (method_call.method_name().compare("sharePdf") == 0) {
      const auto* arguments =
          std::get_if<flutter::EncodableMap>(method_call.arguments());
      auto vName = arguments->find(flutter::EncodableValue("name"));
      auto name = vName != arguments->end() && !vName->second.IsNull()
                      ? std::get<std::string>(vName->second)
                      : std::string{"document.pdf"};
      auto vDoc = arguments->find(flutter::EncodableValue("doc"));
      auto doc = vDoc != arguments->end()
                     ? std::get<std::vector<uint8_t>>(vDoc->second)
                     : std::vector<uint8_t>{};
      auto job = std::make_unique<PrintJob>(&printing, -1);
      auto res = job->sharePdf(doc, name);
      result->Success(flutter::EncodableValue(res ? 1 : 0));
    } else if (method_call.method_name().compare("listPrinters") == 0) {
      // EnumPrinters can stall on network printers.
      auto sharedResult =
          std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>{
              std::move(result)};
      printing.runOnWorker([printing = &printing, sharedResult] {
        auto job = std::make_unique<PrintJob>(printing, -1);
        auto printers = job->listPrinters();
        auto pl = flutter::EncodableList{};
        for (auto printer : printers) {
          auto mp = flutter::EncodableMap{};
          mp[flutter::EncodableValue("name")] =
              flutter::EncodableValue(printer.name);
          mp[flutter::EncodableValue("url")] =
              flutter::EncodableValue(printer.url);
          mp[flutter::EncodableValue("model")] =
              flutter::EncodableValue(printer.model);
          mp[flutter::EncodableValue("location")] =
              flutter::EncodableValue(printer.location);
          mp[flutter::EncodableValue("comment")] =
              flutter::EncodableValue(printer.comment);
          mp[flutter::EncodableValue("default")] =
              flutter::EncodableValue(printer.default);
          mp[flutter::EncodableValue("available")] =
              flutter::EncodableValue(printer.available);
          pl.push_back(mp);
        }
        printing->runOnPlatform(
            [sharedResult, pl] { sharedResult->Success(pl); });
      });
    } else if (method_call.method_name().compare("listPaperSizes") == 0) {
      const auto* arguments =
          std::get_if<flutter::EncodableMap>(method_call.arguments());
      auto vPrinter = arguments->find(flutter::EncodableValue("printer"));
      auto printer = vPrinter != arguments->end()
                         ? std::get<std::string>(vPrinter->second)
                         : std::string{};
      // DeviceCapabilities can stall on network printers.
      auto sharedResult =
          std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>{
              std::move(result)};
      printing.runOnWorker([printing = &printing, printer, sharedResult] {
        auto job = std::make_unique<PrintJob>(printing, -1);
        auto pl = flutter::EncodableList{};
        for (const auto& paper : job->listPaperSizes(printer)) {
          pl.push_back(flutter::EncodableMap{
              {flutter::EncodableValue("id"), flutter::EncodableValue(paper.id)},
              {flutter::EncodableValue("name"),
               flutter::EncodableValue(paper.name)},
              {flutter::EncodableValue("width"),
               flutter::EncodableValue(paper.width)},
              {flutter::EncodableValue("height"),
               flutter::EncodableValue(paper.height)},
          });
        }
        printing->runOnPlatform(
            [sharedResult, pl] { sharedResult->Success(pl); });
      });
    } else if (method_call.method_name().compare("rasterPdf") == 0) {
      const auto* arguments =
          std::get_if<flutter::EncodableMap>(method_call.arguments());
      auto vDoc = arguments->find(flutter::EncodableValue("doc"));
      auto doc = vDoc != arguments->end()
                     ? std::get<std::vector<uint8_t>>(vDoc->second)
                     : std::vector<uint8_t>{};
      auto vPages = arguments->find(flutter::EncodableValue("pages"));
      auto lPages = vPages != arguments->end() && !vPages->second.IsNull()
                        ? std::get<flutter::EncodableList>(vPages->second)
                        : flutter::EncodableList{};
      auto pages = std::vector<int>{};
      for (auto page : lPages) {
        pages.push_back(std::get<int>(page));
      }
      auto vScale = arguments->find(flutter::EncodableValue("scale"));
      auto scale =
          vScale != arguments->end() ? std::get<double>(vScale->second) : 1;
      auto vJob = arguments->find(flutter::EncodableValue("job"));
      auto jobNum = vJob != arguments->end() ? std::get<int>(vJob->second) : -1;
      auto job = std::make_shared<PrintJob>(&printing, jobNum);
      printing.runOnWorker([job, doc = std::move(doc), pages, scale] {
        job->rasterPdf(doc, pages, scale);
      });
      result->Success(nullptr);
    } else if (method_call.method_name().compare("printingInfo") == 0) {
      auto job = std::make_unique<PrintJob>(&printing, -1);
      auto map = flutter::EncodableMap{};
      for (auto item : job->printingInfo()) {
        map[flutter::EncodableValue(item.first)] =
            flutter::EncodableValue(item.second);
      }
      result->Success(map);
    } else {
      result->NotImplemented();
    }
  }
};

}  // namespace nfet

void PrintingPluginRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  nfet::PrintingPlugin::RegisterWithRegistrar(
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar));
}
