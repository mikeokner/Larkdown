import AppKit

final class DocumentWindowController: NSWindowController {
    let splitViewController: EditorSplitViewController

    init(document: LarkdownDocument) {
        let containerViewController = DocumentContainerViewController(document: document)
        self.splitViewController = containerViewController.splitViewController
        let window = NSWindow(contentViewController: containerViewController)
        window.title = document.displayName
        window.setContentSize(NSSize(width: 1120, height: 760))
        window.minSize = NSSize(width: 720, height: 420)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.titlebarAppearsTransparent = false
        super.init(window: window)
        shouldCloseDocument = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }
}
