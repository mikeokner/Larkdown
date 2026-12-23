import AppKit
import LarkdownCore
import UniformTypeIdentifiers

final class LarkdownDocument: NSDocument {
    var text = ""
    private(set) var isClosed = false

    // Captured at load and reused on save so a CRLF file stays CRLF even
    // though the text view inserts LF newlines while editing.
    private(set) var lineEnding: LineEnding = .lf

    private var hasUTF8ByteOrderMark = false

    override var fileURL: URL? {
        didSet {
            if fileURL != oldValue {
                onFileURLChanged?()
            }
        }
    }

    var onFileURLChanged: (() -> Void)?
    var onTextReplaced: (() -> Void)?
    var onWillSave: (() -> Void)?

    override class var autosavesInPlace: Bool {
        true
    }

    override init() {
        super.init()
        hasUndoManager = true
    }

    override func close() {
        isClosed = true
        super.close()
    }

    override func makeWindowControllers() {
        let controller = DocumentWindowController(document: self)
        addWindowController(controller)
    }

    override func data(ofType typeName: String) throws -> Data {
        var state = MarkdownDocumentState(source: text)
        state.lineEnding = lineEnding
        state.hasUTF8ByteOrderMark = hasUTF8ByteOrderMark
        return state.encodedData()
    }

    override func read(from data: Data, ofType typeName: String) throws {
        let state = try MarkdownDocumentState(data: data)
        lineEnding = state.lineEnding
        hasUTF8ByteOrderMark = state.hasUTF8ByteOrderMark
        text = state.source
        onTextReplaced?()
    }

    override func save(
        to url: URL,
        ofType typeName: String,
        for saveOperation: NSDocument.SaveOperationType,
        completionHandler: @escaping ((any Error)?) -> Void
    ) {
        onWillSave?()
        super.save(to: url, ofType: typeName, for: saveOperation, completionHandler: completionHandler)
    }

    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(exportAsPDF(_:)) || menuItem.action == #selector(printDocument(_:)) {
            return !isClosed
        }
        return super.validateMenuItem(menuItem)
    }

    @MainActor
    @objc func exportAsPDF(_ sender: Any?) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = MarkdownPDFExporter.defaultPDFFileName(for: fileURL, displayName: displayName)
        panel.directoryURL = fileURL?.deletingLastPathComponent()

        let source = text
        let documentURL = fileURL
        let printInfo = self.printInfo
        let hostWindow = windowForSheet

        let handleSelection: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK, let destinationURL = panel.url, let self, !self.isClosed else {
                return
            }

            Task { @MainActor [weak self] in
                guard let self, !self.isClosed else { return }
                let exporter = MarkdownPDFExporter()
                do {
                    try await exporter.exportPDF(
                        source: source,
                        documentURL: documentURL,
                        printInfo: printInfo,
                        to: destinationURL,
                        hostWindow: self.windowForSheet
                    )
                } catch {
                    if let window = self.windowForSheet {
                        _ = await NSAlert(error: error).beginSheetModal(for: window)
                    } else {
                        NSAlert(error: error).runModal()
                    }
                }
            }
        }

        if let hostWindow {
            panel.beginSheetModal(for: hostWindow, completionHandler: handleSelection)
        } else {
            handleSelection(panel.runModal())
        }
    }

    @MainActor
    override func printDocument(_ sender: Any?) {
        let source = text
        let documentURL = fileURL
        let printInfo = self.printInfo
        let hostWindow = windowForSheet

        Task { @MainActor [weak self] in
            guard let self, !self.isClosed else { return }
            let exporter = MarkdownPDFExporter()
            do {
                try await exporter.printDocument(
                    source: source,
                    documentURL: documentURL,
                    printInfo: printInfo,
                    hostWindow: hostWindow
                )
            } catch {
                if let window = self.windowForSheet {
                    _ = await NSAlert(error: error).beginSheetModal(for: window)
                } else {
                    NSAlert(error: error).runModal()
                }
            }
        }
    }
}
