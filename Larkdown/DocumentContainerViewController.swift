import AppKit
import LarkdownCore

final class DocumentContainerViewController: NSViewController {
    let splitViewController: EditorSplitViewController
    let bannerView = ExternalChangeBannerView()
    let autoReloadOverlayView = AutoReloadStatusOverlayView()

    private let document: LarkdownDocument
    private var splitTopToViewConstraint: NSLayoutConstraint?
    private var splitTopToBannerConstraint: NSLayoutConstraint?
    private var observers: [NSObjectProtocol] = []
    private var hasInstalledObservers = false

    init(document: LarkdownDocument) {
        self.document = document
        self.splitViewController = EditorSplitViewController(document: document)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    override func loadView() {
        view = NSView()
        addChild(splitViewController)

        bannerView.translatesAutoresizingMaskIntoConstraints = false
        splitViewController.view.translatesAutoresizingMaskIntoConstraints = false
        autoReloadOverlayView.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(bannerView)
        view.addSubview(splitViewController.view)
        view.addSubview(autoReloadOverlayView)

        let topToView = splitViewController.view.topAnchor.constraint(equalTo: view.topAnchor)
        let topToBanner = splitViewController.view.topAnchor.constraint(equalTo: bannerView.bottomAnchor)
        splitTopToViewConstraint = topToView
        splitTopToBannerConstraint = topToBanner

        NSLayoutConstraint.activate([
            bannerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bannerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bannerView.topAnchor.constraint(equalTo: view.topAnchor),

            splitViewController.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            splitViewController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            splitViewController.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            autoReloadOverlayView.topAnchor.constraint(equalTo: splitViewController.view.topAnchor, constant: 10),
            autoReloadOverlayView.trailingAnchor.constraint(equalTo: splitViewController.view.trailingAnchor, constant: -14)
        ])

        bannerView.onReload = { [weak document] in
            document?.reloadFromDisk(interactive: true)
        }
        bannerView.onDismiss = { [weak document] in
            document?.dismissExternalChangeBanner()
        }
        document.onExternalChangeBannerChanged = { [weak self] banner in
            self?.applyBanner(banner)
        }
        document.onDidAutoReload = { [weak self] in
            self?.autoReloadOverlayView.show()
        }
        applyBanner(document.reloadState.banner)
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        installObserversIfNeeded()
    }

    private func applyBanner(_ banner: ExternalDiskChangeBanner) {
        bannerView.update(for: banner)
        let isVisible = banner != .none
        if isVisible {
            autoReloadOverlayView.hideImmediately()
        }
        splitTopToViewConstraint?.isActive = !isVisible
        splitTopToBannerConstraint?.isActive = isVisible
    }

    private func installObserversIfNeeded() {
        guard !hasInstalledObservers, let window = view.window else {
            return
        }
        hasInstalledObservers = true

        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.document.checkForExternalDiskChanges()
            }
        })
        observers.append(center.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.document.checkForExternalDiskChanges()
            }
        })
    }
}
