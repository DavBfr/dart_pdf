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

import Flutter
import Foundation

@objc
public class PrintingPlugin: NSObject, FlutterPlugin {
    private static var instance: PrintingPlugin?
    private var channel: FlutterMethodChannel
    public var jobs = [UInt32: PrintJob]()

    init(_ channel: FlutterMethodChannel) {
        self.channel = channel
        super.init()
        PrintingPlugin.instance = self
    }

    /// Entry point
    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "net.nfet.printing", binaryMessenger: registrar.messenger())
        let instance = PrintingPlugin(channel)
        registrar.addMethodCallDelegate(instance, channel: channel)
        // Publishing is what makes the engine call detachFromEngine(for:).
        registrar.publish(instance)
    }

    public func detachFromEngine(for _: FlutterPluginRegistrar) {
        for job in jobs.values {
            job.cancelPendingLayouts()
        }
        jobs.removeAll()
    }

    /// Flutter method handlers
    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments! as! [String: Any]
        if call.method == "printPdf" {
            let name = args["name"] as! String
            let printer = args["printer"] as? String
            let width = CGFloat((args["width"] as! NSNumber).floatValue)
            let height = CGFloat((args["height"] as! NSNumber).floatValue)
            let marginLeft = CGFloat((args["marginLeft"] as! NSNumber).floatValue)
            let marginTop = CGFloat((args["marginTop"] as! NSNumber).floatValue)
            let marginRight = CGFloat((args["marginRight"] as! NSNumber).floatValue)
            let marginBottom = CGFloat((args["marginBottom"] as! NSNumber).floatValue)
            let printJob = PrintJob(printing: self, index: args["job"] as! Int)
            let dynamic = args["dynamic"] as! Bool
            let forceCustomPrintPaper = args["forceCustomPrintPaper"] as! Bool

            let outputType: UIPrintInfo.OutputType
            switch args["outputType"] as! Int {
            case 0:
                outputType = UIPrintInfo.OutputType.general
            case 1:
                outputType = UIPrintInfo.OutputType.photo
            case 2:
                outputType = UIPrintInfo.OutputType.grayscale
            case 3:
                outputType = UIPrintInfo.OutputType.photoGrayscale
            default:
                outputType = UIPrintInfo.OutputType.general
            }

            jobs[args["job"] as! UInt32] = printJob
            printJob.printPdf(name: name,
                              withPageSize: CGSize(
                                  width: width,
                                  height: height
                              ),
                              andMargin: CGRect(
                                  x: marginLeft,
                                  y: marginTop,
                                  width: width - marginRight - marginLeft,
                                  height: height - marginBottom - marginTop
                              ),
                              withPrinter: printer,
                              dynamically: dynamic,
                              outputType: outputType,
                              forceCustomPrintPaper: forceCustomPrintPaper)
            result(NSNumber(value: 1))
        } else if call.method == "sharePdf" {
            let object = args["doc"] as! FlutterStandardTypedData
            PrintJob.sharePdf(
                data: object.data,
                withSourceRect: CGRect(
                    x: CGFloat((args["x"] as? NSNumber)?.floatValue ?? 0.0),
                    y: CGFloat((args["y"] as? NSNumber)?.floatValue ?? 0.0),
                    width: CGFloat((args["w"] as? NSNumber)?.floatValue ?? 0.0),
                    height: CGFloat((args["h"] as? NSNumber)?.floatValue ?? 0.0)
                ),
                andName: args["name"] as! String,
                subject: args["subject"] as? String,
                body: args["body"] as? String
            )
            result(NSNumber(value: 1))
        } else if call.method == "convertHtml" {
            let width = CGFloat((args["width"] as? NSNumber)?.floatValue ?? 0.0)
            let height = CGFloat((args["height"] as? NSNumber)?.floatValue ?? 0.0)
            let marginLeft = CGFloat((args["marginLeft"] as? NSNumber)?.floatValue ?? 0.0)
            let marginTop = CGFloat((args["marginTop"] as? NSNumber)?.floatValue ?? 0.0)
            let marginRight = CGFloat((args["marginRight"] as? NSNumber)?.floatValue ?? 0.0)
            let marginBottom = CGFloat((args["marginBottom"] as? NSNumber)?.floatValue ?? 0.0)
            let printJob = PrintJob(printing: self, index: args["job"] as! Int)
            jobs[args["job"] as! UInt32] = printJob

            printJob.convertHtml(
                args["html"] as! String,
                withPageSize: CGRect(
                    x: 0.0,
                    y: 0.0,
                    width: width,
                    height: height
                ),
                andMargin: CGRect(
                    x: marginLeft,
                    y: marginTop,
                    width: width - marginRight - marginLeft,
                    height: height - marginBottom - marginTop
                ),
                andBaseUrl: args["baseUrl"] as? String == nil ? nil : URL(string: args["baseUrl"] as! String)
            )
            result(NSNumber(value: 1))
        } else if call.method == "pickPrinter" {
            PrintJob.pickPrinter(result: result, withSourceRect: CGRect(
                x: CGFloat((args["x"] as? NSNumber)?.floatValue ?? 0.0),
                y: CGFloat((args["y"] as? NSNumber)?.floatValue ?? 0.0),
                width: CGFloat((args["w"] as? NSNumber)?.floatValue ?? 0.0),
                height: CGFloat((args["h"] as? NSNumber)?.floatValue ?? 0.0)
            ))
        } else if call.method == "printingInfo" {
            result(PrintJob.printingInfo())
        } else if call.method == "rasterPdf" {
            let doc = args["doc"] as! FlutterStandardTypedData
            let pages = args["pages"] as? [Int]
            let scale = CGFloat((args["scale"] as! NSNumber).floatValue)
            let printJob = PrintJob(printing: self, index: args["job"] as! Int)
            printJob.rasterPdf(data: doc.data,
                               pages: pages,
                               scale: scale)
            result(NSNumber(value: 1))
        } else {
            result(FlutterMethodNotImplemented)
        }
    }

    /// Request the Pdf document from flutter. The document (or an error) comes
    /// back as the method-channel reply. A dlsym-based FFI callback was used here
    /// before, but the exported symbols get stripped from statically linked apps
    /// in App Store distribution builds, silently breaking the lookup and leaving
    /// the print preview waiting forever.
    public func onLayout(printJob: PrintJob, request: PrintJob.LayoutRequest? = nil, width: CGFloat, height: CGFloat, marginLeft: CGFloat, marginTop: CGFloat, marginRight: CGFloat, marginBottom: CGFloat) {
        let arg = [
            "width": width,
            "height": height,
            "marginLeft": marginLeft,
            "marginTop": marginTop,
            "marginRight": marginRight,
            "marginBottom": marginBottom,
            "job": printJob.index,
        ] as [String: Any]

        let send = {
            self.channel.invokeMethod("onLayout", arguments: arg) { result in
                if let data = result as? FlutterStandardTypedData {
                    printJob.setDocument(data.data, for: request)
                } else if let error = result as? FlutterError {
                    printJob.cancelJob(error.message, for: request)
                } else {
                    printJob.cancelJob(nil, for: request)
                }
            }
        }

        // The main thread may be waiting in numberOfPages for this very request,
        // running only Flutter's run loop mode, where the main dispatch queue is
        // not drained. Schedule the send in that mode as well.
        if Thread.isMainThread {
            send()
        } else {
            let mainLoop = CFRunLoopGetMain()
            let modes = [CFRunLoopMode.commonModes.rawValue, PrintJob.flutterRunLoopMode.rawValue] as CFArray
            CFRunLoopPerformBlock(mainLoop, modes, send)
            CFRunLoopWakeUp(mainLoop)
        }
    }

    /// send completion status to flutter
    public func onCompleted(printJob: PrintJob, completed: Bool, error: NSString?) {
        let data: NSDictionary = [
            "completed": completed,
            "error": error as Any,
            "job": printJob.index,
        ]
        jobs.removeValue(forKey: UInt32(printJob.index))
        DispatchQueue.main.async {
            self.channel.invokeMethod("onCompleted", arguments: data)
        }
    }

    /// send html to pdf data result to flutter
    public func onHtmlRendered(printJob: PrintJob, pdfData: Data) {
        let data: NSDictionary = [
            "doc": FlutterStandardTypedData(bytes: pdfData),
            "job": printJob.index,
        ]
        jobs.removeValue(forKey: UInt32(printJob.index))
        DispatchQueue.main.async {
            self.channel.invokeMethod("onHtmlRendered", arguments: data)
        }
    }

    /// send html to pdf conversion error to flutter
    public func onHtmlError(printJob: PrintJob, error: String) {
        let data: NSDictionary = [
            "error": error,
            "job": printJob.index,
        ]
        jobs.removeValue(forKey: UInt32(printJob.index))
        DispatchQueue.main.async {
            self.channel.invokeMethod("onHtmlError", arguments: data)
        }
    }

    /// send pdf to raster data result to flutter
    public func onPageRasterized(printJob: PrintJob, imageData: Data, width: Int, height: Int, isPng: Bool) {
        let data: NSDictionary = [
            "image": FlutterStandardTypedData(bytes: imageData),
            "width": width,
            "height": height,
            "job": printJob.index,
            // Tells the Dart side whether `image` is already PNG-encoded bytes
            // (no decode/re-encode needed) or a raw ARGB buffer (legacy path).
            "isPng": isPng,
        ]
        DispatchQueue.main.async {
            self.channel.invokeMethod("onPageRasterized", arguments: data)
        }
    }

    public func onPageRasterEnd(printJob: PrintJob, error: String?) {
        let data: NSDictionary = [
            "job": printJob.index,
            "error": error as Any,
        ]
        DispatchQueue.main.async {
            self.channel.invokeMethod("onPageRasterEnd", arguments: data)
        }
    }
}
