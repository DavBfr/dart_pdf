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
import ImageIO
import MobileCoreServices
import WebKit

/// A variable that holds the selected printers to prevent recreate it if selected again
/// Each printer will be identified by its URL string
var selectedPrinters = [String: UIPrinter]()

/// Holds the printer after it was picked
var pickedPrinter: UIPrinter?

public class PrintJob: UIPrintPageRenderer, UIPrintInteractionControllerDelegate {
    struct LayoutParams: Equatable {
        let width: CGFloat
        let height: CGFloat
        let marginLeft: CGFloat
        let marginTop: CGFloat
        let marginRight: CGFloat
        let marginBottom: CGFloat
    }

    /// One dynamic-layout document request issued by numberOfPages. Several
    /// numberOfPages calls with the same layout share a request, so it is
    /// awaited through a group that releases every waiter, including ones
    /// that start waiting after it completed.
    public final class LayoutRequest {
        let id: Int
        let params: LayoutParams
        private let group = DispatchGroup()
        private let lock = NSLock()
        private var _completed = false
        private var _succeeded = false

        init(id: Int, params: LayoutParams) {
            self.id = id
            self.params = params
            group.enter()
        }

        var completed: Bool {
            lock.lock()
            defer { lock.unlock() }
            return _completed
        }

        var succeeded: Bool {
            lock.lock()
            defer { lock.unlock() }
            return _succeeded
        }

        func complete(succeeded: Bool) {
            lock.lock()
            if _completed {
                lock.unlock()
                return
            }
            _completed = true
            _succeeded = succeeded
            lock.unlock()
            group.leave()
        }

        func wait() {
            group.wait()
        }
    }

    /// The Flutter engine services its message loop in this run loop mode in
    /// addition to the common modes. UIKit delivers no events in it, which is
    /// what FlutterKeyboardManager relies on to wait for the framework.
    static let flutterRunLoopMode = CFRunLoopMode("fmlMessageLoop" as CFString)

    private var printing: PrintingPlugin
    public var index: Int
    private let pdfDocumentLock = NSLock()
    private var _pdfDocument: CGPDFDocument?
    /// UIKit queries numberOfPages from a background page-count thread
    /// (UIPrintPreviewViewController.updatePageCount) while setDocument and
    /// cancelJob replace the document on the main thread. An unsynchronized
    /// swap lets ARC free the old CGPDFDocument mid-read, crashing in
    /// CGPDFDocumentGetNumberOfPages. All access must go through this lock;
    /// the getter retains the document under the lock so callers always hold
    /// a strong reference to a live object.
    private var pdfDocument: CGPDFDocument? {
        get {
            pdfDocumentLock.lock()
            defer { pdfDocumentLock.unlock() }
            return _pdfDocument
        }
        set {
            pdfDocumentLock.lock()
            defer { pdfDocumentLock.unlock() }
            _pdfDocument = newValue
        }
    }

    private var urlObservation: NSKeyValueObservation?
    private weak var htmlWebView: WKWebView?
    private var htmlConversionFinished = false
    private var htmlRenderScheduled = false
    private var jobName: String?
    private var printerName: String?
    private var orientation: UIPrintInfo.Orientation?
    private let layoutLock = NSLock()
    private var layoutSequence = 0
    private var latestLayoutRequest: LayoutRequest?
    /// Requests sent to Flutter and not answered yet, by id.
    private var pendingLayoutRequests = [Int: LayoutRequest]()
    /// Set once the engine is detached: no layout reply can arrive anymore.
    private var layoutDetached = false
    /// Nesting depth of wait(for:) on the main thread. Main thread only.
    private var mainThreadWaitDepth = 0
    private var dynamic = false
    private var currentSize: CGSize?
    private var forceCustomPrintPaper = false

    public init(printing: PrintingPlugin, index: Int) {
        self.printing = printing
        self.index = index
        super.init()
    }

    override public func drawPage(at pageIndex: Int, in _: CGRect) {
        let ctx = UIGraphicsGetCurrentContext()
        // Hold a strong local reference so a concurrent setDocument can't
        // release the document (and the page it owns) while we draw.
        let document = pdfDocument
        let page = document?.page(at: pageIndex + 1)
        // A finished document (dynamicLayout: false) is fitted to the paper
        // instead of drawn at its own size from the top-left corner.
        if !dynamic, let ctx, let page {
            drawFitted(page, in: ctx)
            return
        }
        ctx?.scaleBy(x: 1.0, y: -1.0)
        ctx?.translateBy(x: 0.0, y: -paperRect.size.height)
        if page != nil {
            ctx?.drawPDFPage(page!)
        }
    }

    /// Returns the request to wait on for this layout, and whether it is new
    /// and must be sent to Flutter, or nil once the engine is detached. UIKit
    /// asks for the page count again for changes that keep the same layout
    /// (e.g. scaling); those reuse the latest request instead of regenerating
    /// the same document.
    private func layoutRequest(for params: LayoutParams) -> (request: LayoutRequest, isNew: Bool)? {
        layoutLock.lock()
        defer { layoutLock.unlock() }
        if layoutDetached {
            return nil
        }
        if let latest = latestLayoutRequest, latest.params == params, !latest.completed || latest.succeeded {
            return (latest, false)
        }
        layoutSequence += 1
        let request = LayoutRequest(id: layoutSequence, params: params)
        latestLayoutRequest = request
        pendingLayoutRequests[request.id] = request
        return (request, true)
    }

    private func wait(for request: LayoutRequest) {
        guard Thread.isMainThread else {
            request.wait()
            return
        }

        // After a paper or scaling change UIKit asks on the main thread, from
        // inside its event handling. Dart and the reply both run on the main
        // thread, so blocking would deadlock, and running the default mode would
        // let UIKit dispatch the next touch re-entrantly: repeated taps then nest
        // sendEvent: until UIKit aborts. Like FlutterKeyboardManager, run only
        // Flutter's message loop until the reply stops it (see finish(_:succeeded:)).
        // The main dispatch queue is not drained in that mode, so onLayout must
        // not await a plugin that handles its method calls on the main queue.
        mainThreadWaitDepth += 1
        defer { mainThreadWaitDepth -= 1 }
        while !request.completed {
            // Stopped when any layout reply arrives; loop until it is ours.
            let result = CFRunLoopRunInMode(PrintJob.flutterRunLoopMode, Date.distantFuture.timeIntervalSinceNow, false)
            if result == .finished {
                // Nothing is registered in Flutter's mode (Flutter no longer uses
                // it), so this wait would never end.
                break
            }
        }
    }

    /// Completes a request with its reply, which Flutter delivers on the main
    /// thread. When the main thread is waiting in wait(for:), the reply runs
    /// inside that run loop, so stopping the current run loop ends the wait.
    private func finish(_ request: LayoutRequest?, succeeded: Bool) {
        assert(Thread.isMainThread)
        if let request {
            layoutLock.lock()
            pendingLayoutRequests[request.id] = nil
            layoutLock.unlock()
            request.complete(succeeded: succeeded)
        }
        if mainThreadWaitDepth > 0 {
            CFRunLoopStop(CFRunLoopGetCurrent())
        }
    }

    /// Releases the callers waiting for layout replies once the engine is
    /// detached: those replies will never arrive, and no new request is sent.
    func cancelPendingLayouts() {
        layoutLock.lock()
        layoutDetached = true
        let requests = Array(pendingLayoutRequests.values)
        layoutLock.unlock()
        for request in requests {
            finish(request, succeeded: false)
        }
        let cancelHtml = { [self] in
            htmlConversionFinished = true
            urlObservation = nil
            htmlWebView?.removeFromSuperview()
            htmlWebView = nil
        }
        if Thread.isMainThread {
            cancelHtml()
        } else {
            DispatchQueue.main.async(execute: cancelHtml)
        }
    }

    /// A slow reply for a paper size the user has already left must not
    /// replace the document of the current one.
    private func isLatest(_ request: LayoutRequest?) -> Bool {
        guard let request else { return true }
        layoutLock.lock()
        defer { layoutLock.unlock() }
        return request.id == layoutSequence
    }

    /// The page as it shows, its /Rotate applied.
    static func shownSize(of page: CGPDFPage) -> CGSize {
        let box = page.getBoxRect(.cropBox)
        let quarterTurns = ((Int(page.rotationAngle) / 90) % 4 + 4) % 4
        return quarterTurns % 2 == 0
            ? box.size
            : CGSize(width: box.height, height: box.width)
    }

    /// Draws [page] centred in the printable area. A page larger than the
    /// area is shrunk to fit, a smaller one keeps its size, and a page whose
    /// orientation differs from the paper's is turned a quarter
    /// counter-clockwise, its top to the paper's left, as Preview's Auto
    /// Rotate does.
    private func drawFitted(_ page: CGPDFPage, in ctx: CGContext) {
        let target = printableRect
        let shown = PrintJob.shownSize(of: page)
        let turn = shown.width != shown.height &&
            (shown.width > shown.height) != (target.width > target.height)
        let footprint = turn
            ? CGSize(width: shown.height, height: shown.width)
            : shown
        let scale = min(
            1.0,
            target.width / footprint.width,
            target.height / footprint.height
        )
        let box = page.getBoxRect(.cropBox)
        ctx.saveGState()
        ctx.translateBy(x: target.midX, y: target.midY)
        // From here on y grows upwards, as in the PDF.
        ctx.scaleBy(x: scale, y: -scale)
        if turn {
            ctx.rotate(by: .pi / 2)
        }
        // /Rotate turns the page clockwise.
        ctx.rotate(by: -CGFloat(page.rotationAngle) * .pi / 180)
        ctx.translateBy(x: -box.midX, y: -box.midY)
        ctx.clip(to: box)
        ctx.drawPDFPage(page)
        ctx.restoreGState()
    }

    func cancelJob(_ error: String?, for request: LayoutRequest? = nil) {
        if dynamic {
            if isLatest(request) {
                pdfDocument = nil
            }
            finish(request, succeeded: false)
        } else {
            pdfDocument = nil
            printing.onCompleted(printJob: self, completed: false, error: error as NSString?)
        }
    }

    private static func loadDocument(_ data: Data?) -> CGPDFDocument? {
        // An empty or malformed document must not crash: CGDataProvider returns
        // nil for empty data, and CGPDFDocument returns nil for invalid data.
        guard let data, !data.isEmpty, let dataProvider = CGDataProvider(data: data as CFData) else {
            return nil
        }
        return CGPDFDocument(dataProvider)
    }

    func setDocument(_ data: Data?, for request: LayoutRequest? = nil) {
        if dynamic {
            let document = PrintJob.loadDocument(data)
            if isLatest(request) {
                pdfDocument = document
            }
            // Unblock the callers waiting in numberOfPages
            finish(request, succeeded: document != nil)
            return
        }

        pdfDocument = PrintJob.loadDocument(data)

        if pdfDocument == nil {
            printing.onCompleted(printJob: self, completed: false, error: "Unable to load the PDF document")
            return
        }

        // The paper turns with the first page, so a wide document prints
        // landscape; drawFitted turns the pages that differ.
        if let first = pdfDocument?.page(at: 1) {
            let shown = PrintJob.shownSize(of: first)
            orientation = shown.width > shown.height ? .landscape : .portrait
        }

        DispatchQueue.main.async { [self] in
            let controller = UIPrintInteractionController.shared
            controller.delegate = self

            let printInfo = UIPrintInfo.printInfo()
            let strippedJobName = jobName!.hasSuffix(".pdf") ? String(jobName!.dropLast(4)) : jobName!
            printInfo.jobName = strippedJobName
            printInfo.outputType = .general
            if orientation != nil {
                printInfo.orientation = orientation!
                orientation = nil
            }
            controller.printInfo = printInfo
            controller.printPageRenderer = self

            if self.printerName != nil {
                let printerURL = URL(string: self.printerName!)

                if printerURL == nil {
                    self.printing.onCompleted(printJob: self, completed: false, error: "Unable to find printer URL")
                    return
                }

                let printerURLString = printerURL!.absoluteString

                if !selectedPrinters.keys.contains(printerURLString) {
                    selectedPrinters[printerURLString] = UIPrinter(url: printerURL!)
                }

                selectedPrinters[printerURLString]!.contactPrinter { available in
                    if !available {
                        self.printing.onCompleted(printJob: self, completed: false, error: "Printer not available")
                        return
                    }

                    controller.print(to: selectedPrinters[printerURLString]!, completionHandler: self.completionHandler)
                }
            } else {
                controller.present(animated: true, completionHandler: self.completionHandler)
            }
        }
    }

    override public var numberOfPages: Int {
        if dynamic {
            let params = LayoutParams(
                width: paperRect.size.width,
                height: paperRect.size.height,
                marginLeft: printableRect.origin.x,
                marginTop: printableRect.origin.y,
                marginRight: paperRect.size.width - (printableRect.origin.x + printableRect.size.width),
                marginBottom: paperRect.size.height - (printableRect.origin.y + printableRect.size.height)
            )
            if let (request, isNew) = layoutRequest(for: params) {
                if isNew {
                    printing.onLayout(
                        printJob: self,
                        request: request,
                        width: params.width,
                        height: params.height,
                        marginLeft: params.marginLeft,
                        marginTop: params.marginTop,
                        marginRight: params.marginRight,
                        marginBottom: params.marginBottom
                    )
                }
                wait(for: request)
            }
        }

        return pdfDocument?.numberOfPages ?? 0
    }

    func completionHandler(printController _: UIPrintInteractionController, completed: Bool, error: Error?) {
        if !completed, error != nil {
            print("Unable to print: \(error?.localizedDescription ?? "unknown error")")
        }

        printing.onCompleted(printJob: self, completed: completed, error: error?.localizedDescription as NSString?)
    }

    public func printInteractionController(_: UIPrintInteractionController, choosePaper paperList: [UIPrintPaper]) -> UIPrintPaper {
        if currentSize == nil {
            return paperList[0]
        }

        if forceCustomPrintPaper {
            return CustomPrintPaper(size: currentSize!)
        }

        for paper in paperList {
            if (paper.paperSize.width == currentSize!.width && paper.paperSize.height == currentSize!.height) ||
                (paper.paperSize.width == currentSize!.height && paper.paperSize.height == currentSize!.width)
            {
                return paper
            }
        }

        return UIPrintPaper.bestPaper(forPageSize: currentSize!, withPapersFrom: paperList)
    }

    func printPdf(name: String, withPageSize size: CGSize, andMargin margin: CGRect, withPrinter printerID: String?, dynamically dyn: Bool, outputType type: UIPrintInfo.OutputType, forceCustomPrintPaper: Bool = false) {
        currentSize = size
        dynamic = dyn
        self.forceCustomPrintPaper = forceCustomPrintPaper

        let printing = UIPrintInteractionController.isPrintingAvailable
        if !printing {
            self.printing.onCompleted(printJob: self, completed: false, error: "Printing not available")
            return
        }

        if size.width > size.height {
            orientation = UIPrintInfo.Orientation.landscape
        }

        // Strip .pdf extension as UIPrintInteractionController appends it automatically
        jobName = name.hasSuffix(".pdf") ? String(name.dropLast(4)) : name
        printerName = printerID

        let controller = UIPrintInteractionController.shared
        controller.delegate = self

        let printInfo = UIPrintInfo.printInfo()
        printInfo.jobName = jobName!
        printInfo.outputType = type
        if orientation != nil {
            printInfo.orientation = orientation!
            orientation = nil
        }
        controller.printInfo = printInfo
        controller.showsPaperSelectionForLoadedPapers = true

        controller.printPageRenderer = self

        if printerID != nil {
            let printerURL = URL(string: printerID!)

            if printerURL == nil {
                self.printing.onCompleted(printJob: self, completed: false, error: "Unable to find printer URL")
                return
            }

            let printerURLString = printerURL!.absoluteString

            if !selectedPrinters.keys.contains(printerURLString) {
                selectedPrinters[printerURLString] = UIPrinter(url: printerURL!)
            }

            // Sometimes using UIPrinter(url:) gives a non-contactable printer.
            // https://stackoverflow.com/questions/34602302/creating-a-working-uiprinter-object-from-url-for-dialogue-free-printing
            // This lets use a printer saved during picking and fall back using a printer created with UIPrinter(url:)
            if pickedPrinter != nil, selectedPrinters[printerURLString]!.url == pickedPrinter?.url {
                controller.print(to: pickedPrinter!, completionHandler: completionHandler)
                return
            }

            selectedPrinters[printerURLString]!.contactPrinter { available in
                if !available {
                    self.printing.onCompleted(printJob: self, completed: false, error: "Printer not available")
                    return
                }

                controller.print(to: selectedPrinters[printerURLString]!, completionHandler: self.completionHandler)
            }
            return
        }

        if dynamic {
            controller.present(animated: true, completionHandler: completionHandler)
            return
        }

        self.printing.onLayout(
            printJob: self,
            width: size.width,
            height: size.height,
            marginLeft: margin.minX,
            marginTop: margin.minY,
            marginRight: size.width - margin.maxX,
            marginBottom: size.height - margin.maxY
        )
    }

    /// UIScene-safe key window lookup. `UIApplication.shared.keyWindow` and
    /// `UIApplication.shared.delegate.window` are nil under UISceneDelegate
    /// (deprecated in iOS 26, mandatory when building with the iOS 27 SDK), so
    /// resolve the key window from the connected window scenes instead.
    static func sceneKeyWindow() -> UIWindow? {
        if #available(iOS 13.0, *) {
            let windows = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap { $0.windows }
            return windows.first(where: { $0.isKeyWindow }) ?? windows.first
        }
        // iOS < 13 has no UIScene; fall back to the app delegate's window.
        return UIApplication.shared.delegate?.window ?? nil
    }

    static func sharePdf(data: Data, withSourceRect rect: CGRect, andName name: String, subject: String?, body: String?) {
        let tmpDirURL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let fileURL = tmpDirURL.appendingPathComponent(name)

        do {
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("sharePdf error: \(error.localizedDescription)")
            return
        }

        var items: [Any] = [fileURL]
        if let body, !body.isEmpty {
            items.append(body)
        }
        let activityViewController = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let subject, !subject.isEmpty {
            activityViewController.setValue(subject, forKey: "subject")
        }
        if UIDevice.current.userInterfaceIdiom == .pad {
            let controller: UIViewController? = PrintJob.sceneKeyWindow()?.rootViewController
            activityViewController.popoverPresentationController?.sourceView = controller?.view
            activityViewController.popoverPresentationController?.sourceRect = rect
        }
        PrintJob.sceneKeyWindow()?.rootViewController?.present(activityViewController, animated: true)
    }

    func convertHtml(_ data: String, withPageSize rect: CGRect, andMargin margin: CGRect, andBaseUrl baseUrl: URL?) {
        // UIScene fix: delegate.window is nil under UISceneDelegate; force-
        // unwrapping it crashed convertHtml. Use the scene key window instead.
        let viewController = PrintJob.sceneKeyWindow()?.rootViewController
        guard let rootView = viewController?.view else {
            printing.onHtmlError(printJob: self, error: "No key window available to render HTML to PDF")
            return
        }

        // Use an isolated in-memory data store instead of wiping
        // WKWebsiteDataStore.default(), which is shared with any visible
        // WKWebView in the app and would otherwise delete its cookies and
        // localStorage after every conversion.
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore.nonPersistent()

        let wkWebView = WKWebView(frame: rootView.bounds, configuration: configuration)
        wkWebView.isHidden = true
        rootView.addSubview(wkWebView)
        htmlWebView = wkWebView

        htmlConversionFinished = false
        htmlRenderScheduled = false

        // Watchdog: always complete so the Dart future cannot hang forever.
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self, weak wkWebView] in
            guard let self = self, !self.htmlConversionFinished else { return }
            self.htmlConversionFinished = true
            self.urlObservation = nil
            wkWebView?.removeFromSuperview()
            self.htmlWebView = nil
            self.printing.onHtmlError(printJob: self, error: "Timed out while rendering HTML to PDF")
        }

        // Only render once loading has finished (isLoading == false). Firing
        // when loading starts can render an incomplete document and report a
        // result twice.
        urlObservation = wkWebView.observe(\.isLoading, options: [.new], changeHandler: { [weak self] webView, _ in
            guard let self = self, !webView.isLoading, !self.htmlConversionFinished, !self.htmlRenderScheduled else { return }
            self.htmlRenderScheduled = true

            let render = { [weak self, weak webView] in
                guard let self = self, let webView = webView else { return }
                self.renderHtmlPdf(from: webView, pageRect: rect, printableRect: margin)
            }

            if #available(iOS 14.0, *) {
                // Wait for embedded web fonts to finish loading so the PDF is
                // not drawn with fallback fonts, then let layout settle briefly.
                webView.callAsyncJavaScript(
                    "if (document.fonts && document.fonts.ready) { await document.fonts.ready; } return true;",
                    arguments: [:],
                    in: nil,
                    in: .page
                ) { _ in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: render)
                }
            } else {
                // Workaround for local image loading on older iOS versions.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: render)
            }
        })

        wkWebView.loadHTMLString(data, baseURL: baseUrl ?? Bundle.main.bundleURL)
    }

    /// Draws the loaded web page into a PDF and reports it at most once.
    private func renderHtmlPdf(from wkWebView: WKWebView, pageRect rect: CGRect, printableRect margin: CGRect) {
        if htmlConversionFinished { return }
        htmlConversionFinished = true
        urlObservation = nil

        // assign the print formatter to the print page renderer
        let renderer = UIPrintPageRenderer()
        renderer.addPrintFormatter(wkWebView.viewPrintFormatter(), startingAtPageAt: 0)

        // assign paperRect and printableRect values
        renderer.setValue(rect, forKey: "paperRect")
        renderer.setValue(margin, forKey: "printableRect")

        // create pdf context and draw each page
        let pdfData = NSMutableData()
        UIGraphicsBeginPDFContextToData(pdfData, rect, nil)

        for i in 0 ..< renderer.numberOfPages {
            UIGraphicsBeginPDFPage()
            renderer.drawPage(at: i, in: UIGraphicsGetPDFContextBounds())
        }

        UIGraphicsEndPDFContext()

        wkWebView.removeFromSuperview()
        htmlWebView = nil

        printing.onHtmlRendered(printJob: self, pdfData: pdfData as Data)
    }

    static func pickPrinter(result: @escaping FlutterResult, withSourceRect rect: CGRect) {
        let controller = UIPrinterPickerController(initiallySelectedPrinter: nil)

        let pickPrinterCompletionHandler: UIPrinterPickerController.CompletionHandler = {
            (printerPickerController: UIPrinterPickerController, completed: Bool, error: Error?) in
            if !completed, error != nil {
                print("Unable to pick printer: \(error?.localizedDescription ?? "unknown error")")
                result(nil)
                return
            }

            if printerPickerController.selectedPrinter == nil {
                result(nil)
                return
            }

            let printer = printerPickerController.selectedPrinter!
            // UIPrinter.url is non-optional in Swift but the underlying ObjC NSURL can be
            // nil for partially resolved printers (e.g. discovered over a personal hotspot);
            // force-bridging a nil NSURL to URL traps at runtime. Read it via KVC instead.
            guard let url = printer.value(forKey: "URL") as? URL else {
                result(nil)
                return
            }
            let data: NSDictionary = [
                "url": url.absoluteString as Any,
                "name": printer.displayName as Any,
                "model": printer.makeAndModel as Any,
                "location": printer.displayLocation as Any,
            ]

            pickedPrinter = printer

            result(data)
        }

        if UIDevice.current.userInterfaceIdiom == .pad {
            let viewController: UIViewController? = PrintJob.sceneKeyWindow()?.rootViewController
            if viewController != nil {
                controller.present(from: rect, in: viewController!.view, animated: true, completionHandler: pickPrinterCompletionHandler)
                return
            }
        }

        controller.present(animated: true, completionHandler: pickPrinterCompletionHandler)
    }

    public func rasterPdf(data: Data, pages: [Int]?, scale: CGFloat) {
        guard
            let provider = CGDataProvider(data: data as CFData),
            let document = CGPDFDocument(provider)
        else {
            printing.onPageRasterEnd(printJob: self, error: "Cannot raster a malformed PDF file")
            return
        }

        DispatchQueue.global().async {
            let pageCount = document.numberOfPages

            for pageNum in pages ?? Array(0 ... pageCount - 1) {
                guard let page = document.page(at: pageNum + 1) else { continue }
                let angle = CGFloat(page.rotationAngle) * CGFloat.pi / -180
                let rectCrop = page.getBoxRect(.cropBox)
                let width = Int(abs((cos(angle) * rectCrop.width + sin(angle) * rectCrop.height) * scale))
                let height = Int(abs((cos(angle) * rectCrop.height + sin(angle) * rectCrop.width) * scale))
                let stride = width * 4
                var rawData = Data(repeating: 0, count: stride * height)
                var cgImage: CGImage?

                rawData.withUnsafeMutableBytes { (outputBytes: UnsafeMutableRawBufferPointer) in
                    let rgb = CGColorSpaceCreateDeviceRGB()
                    let context = CGContext(
                        data: outputBytes.baseAddress?.assumingMemoryBound(to: UInt8.self),
                        width: width,
                        height: height,
                        bitsPerComponent: 8,
                        bytesPerRow: stride,
                        space: rgb,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                    )

                    if context != nil {
                        context!.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
                        context!.scaleBy(x: scale, y: scale)
                        context!.rotate(by: angle)
                        // drawPDFPage draws in PDF user space with no offset for the
                        // crop box, so center on the crop box itself: its origin is
                        // not always (0, 0), nor at the top right of the media box.
                        context!.translateBy(x: -rectCrop.midX, y: -rectCrop.midY)
                        context!.drawPDFPage(page)
                        cgImage = context!.makeImage()
                    }
                }

                // Compress to PNG (lossless) right after rendering, instead of shipping
                // the raw ARGB buffer across the MethodChannel. Mirrors the Android fix:
                // avoids a multi-ten-megabyte uncompressed allocation per page crossing
                // the channel. Falls back to the raw buffer if encoding somehow fails.
                var pngData: Data?
                if let cgImage = cgImage {
                    let mutableData = NSMutableData()
                    if let destination = CGImageDestinationCreateWithData(mutableData, kUTTypePNG, 1, nil) {
                        CGImageDestinationAddImage(destination, cgImage, nil)
                        if CGImageDestinationFinalize(destination) {
                            pngData = mutableData as Data
                        }
                    }
                }

                DispatchQueue.main.sync {
                    self.printing.onPageRasterized(
                        printJob: self,
                        imageData: pngData ?? rawData,
                        width: width,
                        height: height,
                        isPng: pngData != nil
                    )
                }
            }

            DispatchQueue.main.sync {
                self.printing.onPageRasterEnd(printJob: self, error: nil)
            }
        }
    }

    public static func printingInfo() -> NSDictionary {
        return [
            "directPrint": true,
            "dynamicLayout": true,
            "canPrint": true,
            "canShare": true,
            "canRaster": true,
            "canListPrinters": false,
        ]
    }
}
