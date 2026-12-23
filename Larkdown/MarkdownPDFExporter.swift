import AppKit
import LarkdownCore
import WebKit

enum MarkdownPDFExportError: LocalizedError {
    case navigationFailed(Error)
    case navigationTimedOut
    case printOperationFailed
    case emptyOutput

    var errorDescription: String? {
        switch self {
        case .navigationFailed(let error):
            return error.localizedDescription
        case .navigationTimedOut:
            return "Timed out preparing the rendered preview for PDF export."
        case .printOperationFailed:
            return "Unable to generate PDF output from the rendered preview."
        case .emptyOutput:
            return "The exported PDF file was empty."
        }
    }
}

@MainActor
final class MarkdownPDFExporter: NSObject, WKNavigationDelegate {
    private let offscreenWindow: NSWindow
    private let webView: WKWebView
    private var currentBaseURL: URL?
    private var activeNavigation: WKNavigation?
    private var navigationContinuation: CheckedContinuation<Void, Error>?
    private var printContinuation: CheckedContinuation<Bool, Never>?
    private var retainedSelf: MarkdownPDFExporter?

    override init() {
        let contentRect = NSRect(x: 0, y: 0, width: 800, height: 600)
        let window = NSWindow(
            contentRect: contentRect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.setURLSchemeHandler(PreviewResourceSchemeHandler(), forURLScheme: PreviewResource.scheme)

        let webView = WKWebView(frame: contentRect, configuration: configuration)
        webView.appearance = NSAppearance(named: .aqua)
        window.contentView = webView

        self.offscreenWindow = window
        self.webView = webView
        super.init()
        webView.navigationDelegate = self
    }

    static func defaultPDFFileName(for documentURL: URL?, displayName: String) -> String {
        if let documentURL {
            let base = documentURL.deletingPathExtension().lastPathComponent
            if !base.isEmpty {
                return base + ".pdf"
            }
        }

        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseName = (trimmed as NSString).deletingPathExtension
        let stem = baseName.isEmpty ? (trimmed.isEmpty ? "Untitled" : trimmed) : baseName
        return stem + ".pdf"
    }

    func exportPDF(
        source: String,
        documentURL: URL?,
        printInfo basePrintInfo: NSPrintInfo,
        to destinationURL: URL,
        hostWindow: NSWindow?
    ) async throws {
        try await loadRenderedDocument(source: source, documentURL: documentURL)

        let printInfo = configuredPrintInfo(from: basePrintInfo)
        printInfo.jobDisposition = .save
        printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = destinationURL

        let operation = webView.printOperation(with: printInfo)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false

        let succeeded = await runPrintOperation(operation, hostWindow: hostWindow)
        guard succeeded else {
            throw MarkdownPDFExportError.printOperationFailed
        }

        let attributes = try? FileManager.default.attributesOfItem(atPath: destinationURL.path)
        let fileSize = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        guard fileSize > 0 else {
            throw MarkdownPDFExportError.emptyOutput
        }
    }

    func printDocument(
        source: String,
        documentURL: URL?,
        printInfo basePrintInfo: NSPrintInfo,
        hostWindow: NSWindow?
    ) async throws {
        try await loadRenderedDocument(source: source, documentURL: documentURL)

        let printInfo = configuredPrintInfo(from: basePrintInfo)
        printInfo.jobDisposition = .spool

        let operation = webView.printOperation(with: printInfo)
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true

        _ = await runPrintOperation(operation, hostWindow: hostWindow)
    }

    private func configuredPrintInfo(from basePrintInfo: NSPrintInfo) -> NSPrintInfo {
        let info = basePrintInfo.copy() as? NSPrintInfo ?? NSPrintInfo()
        info.topMargin = 54
        info.bottomMargin = 54
        info.leftMargin = 54
        info.rightMargin = 54
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        info.dictionary()[NSPrintInfo.AttributeKey(rawValue: "WebKitPrintBackgrounds")] = true
        return info
    }

    private func loadRenderedDocument(source: String, documentURL: URL?) async throws {
        let rendered = MarkdownRenderer().render(source: source)
        let baseURL = documentURL.map(PreviewResource.baseURL(forDocumentAt:))
        currentBaseURL = baseURL

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            navigationContinuation = continuation
            activeNavigation = webView.loadHTMLString(rendered.previewDocument, baseURL: baseURL)

            DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(15)) { [weak self] in
                guard let self, let pending = self.navigationContinuation else {
                    return
                }
                self.navigationContinuation = nil
                pending.resume(throwing: MarkdownPDFExportError.navigationTimedOut)
            }
        }

        await waitForImagesToSettle()
    }

    private func waitForImagesToSettle() async {
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            let allComplete = await evaluateBooleanJavaScript("Array.from(document.images).every(img => img.complete)")
            if allComplete {
                return
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    private func evaluateBooleanJavaScript(_ script: String) async -> Bool {
        await withCheckedContinuation { continuation in
            webView.evaluateJavaScript(script) { result, _ in
                continuation.resume(returning: (result as? Bool) ?? true)
            }
        }
    }

    private func runPrintOperation(_ operation: NSPrintOperation, hostWindow: NSWindow?) async -> Bool {
        await withCheckedContinuation { continuation in
            retainedSelf = self
            printContinuation = continuation
            operation.runModal(
                for: hostWindow ?? offscreenWindow,
                delegate: self,
                didRun: #selector(printOperationDidRun(_:success:contextInfo:)),
                contextInfo: nil
            )
        }
    }

    @objc private func printOperationDidRun(
        _ printOperation: NSPrintOperation,
        success: Bool,
        contextInfo: UnsafeMutableRawPointer?
    ) {
        let continuation = printContinuation
        printContinuation = nil
        retainedSelf = nil
        continuation?.resume(returning: success)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard navigation === activeNavigation else { return }
        let continuation = navigationContinuation
        navigationContinuation = nil
        continuation?.resume()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        guard navigation === activeNavigation else { return }
        let continuation = navigationContinuation
        navigationContinuation = nil
        continuation?.resume(throwing: MarkdownPDFExportError.navigationFailed(error))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        guard navigation === activeNavigation else { return }
        let continuation = navigationContinuation
        navigationContinuation = nil
        continuation?.resume(throwing: MarkdownPDFExportError.navigationFailed(error))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        let continuation = navigationContinuation
        navigationContinuation = nil
        continuation?.resume(throwing: MarkdownPDFExportError.printOperationFailed)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else { return .cancel }
        if navigationAction.navigationType != .linkActivated,
           navigationAction.targetFrame?.isMainFrame == true,
           url.scheme == "about" || url == currentBaseURL {
            return .allow
        }
        return .cancel
    }
}
