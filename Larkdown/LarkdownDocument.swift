import AppKit
import LarkdownCore

final class LarkdownDocument: NSDocument {
    var text = ""
    private(set) var isClosed = false
    private(set) var reloadState = DocumentReloadState()

    // Captured at load and reused on save so a CRLF file stays CRLF even
    // though the text view inserts LF newlines while editing.
    private(set) var lineEnding: LineEnding = .lf

    private var hasUTF8ByteOrderMark = false
    private let fileMonitor = DocumentFileMonitor()
    private var inFlightOwnWriteCount = 0
    private var lastObservedDiskDigest: Data?

    override var fileURL: URL? {
        didSet {
            if fileURL != oldValue {
                handleFileURLChange(from: oldValue)
                onFileURLChanged?()
            }
        }
    }

    var onFileURLChanged: (() -> Void)?
    var onTextReplaced: (() -> Void)?
    var onWillSave: (() -> Void)?
    var onExternalChangeBannerChanged: ((ExternalDiskChangeBanner) -> Void)?
    var onDidAutoReload: (() -> Void)?

    override class var autosavesInPlace: Bool {
        true
    }

    override init() {
        super.init()
        hasUndoManager = true
        fileMonitor.onChange = { [weak self] in
            self?.checkForExternalDiskChanges()
        }
    }

    override func close() {
        isClosed = true
        fileMonitor.stop()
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

        let digest = DocumentFileMonitor.digest(of: data)
        lastObservedDiskDigest = digest
        reloadState.recordLoadedFromDisk(digest: digest)
        onExternalChangeBannerChanged?(reloadState.banner)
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

    override func writeSafely(
        to url: URL,
        ofType typeName: String,
        for saveOperation: NSDocument.SaveOperationType
    ) throws {
        let updatesBackingFile = saveOperation == .saveOperation
            || saveOperation == .saveAsOperation
            || saveOperation == .autosaveInPlaceOperation

        if updatesBackingFile {
            inFlightOwnWriteCount += 1
        }
        defer {
            if updatesBackingFile {
                inFlightOwnWriteCount -= 1
            }
        }

        try super.writeSafely(to: url, ofType: typeName, for: saveOperation)

        if updatesBackingFile {
            let digest = DocumentFileMonitor.fileDigest(at: url)
            lastObservedDiskDigest = digest
            reloadState.recordSavedToDisk(digest: digest)
            onExternalChangeBannerChanged?(reloadState.banner)
            fileMonitor.start(watching: url)
        }
    }

    // Check external changes through our own per-document policy instead of
    // letting NSDocument auto-revert unconditionally.
    override func presentedItemDidChange() {
        DispatchQueue.main.async { [weak self] in
            self?.checkForExternalDiskChanges()
        }
    }

    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(toggleAutoReload(_:)) {
            menuItem.state = reloadState.isAutoReloadEnabled ? .on : .off
            return !isClosed
        }
        return super.validateMenuItem(menuItem)
    }

    func noteLocalEdit() {
        reloadState.recordLocalEdit()
    }

    func checkForExternalDiskChanges() {
        guard !isClosed, inFlightOwnWriteCount == 0, let url = fileURL else {
            return
        }
        guard let diskDigest = DocumentFileMonitor.fileDigest(at: url) else {
            return
        }

        lastObservedDiskDigest = diskDigest
        let action = reloadState.evaluateDiskChange(newDigest: diskDigest, hasUnsavedChanges: isDocumentEdited)
        switch action {
        case .ignore:
            break
        case .autoReload:
            reloadFromDisk(interactive: false)
        case .showBanner, .clearBanner:
            onExternalChangeBannerChanged?(reloadState.banner)
        }
    }

    func reloadFromDisk(interactive: Bool = false) {
        guard !isClosed, let url = fileURL, let fileType else {
            return
        }

        do {
            try revert(toContentsOf: url, ofType: fileType)
            fileMonitor.start(watching: url)
            if !interactive {
                onDidAutoReload?()
            }
        } catch {
            if interactive {
                NSAlert(error: error).runModal()
            }
        }
    }

    func dismissExternalChangeBanner() {
        let currentDigest = lastObservedDiskDigest ?? fileURL.flatMap(DocumentFileMonitor.fileDigest(at:))
        reloadState.dismissBanner(currentDiskDigest: currentDigest)
        onExternalChangeBannerChanged?(reloadState.banner)
    }

    @objc func toggleAutoReload(_ sender: Any?) {
        let nextEnabled = !reloadState.isAutoReloadEnabled
        let action = reloadState.setAutoReloadEnabled(nextEnabled, hasUnsavedChanges: isDocumentEdited)
        if action == .autoReload {
            reloadFromDisk(interactive: true)
        } else if reloadState.isAutoReloadEnabled {
            checkForExternalDiskChanges()
        }
    }

    private func handleFileURLChange(from oldValue: URL?) {
        guard let url = fileURL else {
            fileMonitor.stop()
            return
        }

        fileMonitor.start(watching: url)
        if oldValue != nil || reloadState.lastKnownDiskDigest == nil {
            let digest = DocumentFileMonitor.fileDigest(at: url)
            lastObservedDiskDigest = digest
            reloadState.resetForNewURL(diskDigest: digest)
            onExternalChangeBannerChanged?(reloadState.banner)
        }
    }
}
