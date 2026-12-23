import AppKit
import LarkdownCore

final class ExternalChangeBannerView: NSView {
    var onReload: (() -> Void)?
    var onDismiss: (() -> Void)?

    private let iconView = NSImageView()
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private let reloadButton = NSButton(title: "Reload", target: nil, action: nil)
    private let dismissButton = NSButton(title: "Dismiss", target: nil, action: nil)
    private let separator = NSBox()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configure()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override var wantsUpdateLayer: Bool {
        true
    }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let base = NSColor.controlBackgroundColor
            let accent = NSColor.systemYellow.withAlphaComponent(0.12)
            layer?.backgroundColor = base.blended(withFraction: 0.12, of: accent)?.cgColor ?? base.cgColor
        }
    }

    func update(for banner: ExternalDiskChangeBanner) {
        switch banner {
        case .none:
            isHidden = true
        case .changedOnDisk(let afterLocalEdits):
            messageLabel.stringValue = afterLocalEdits
                ? "This file changed on disk since you made edits. Auto-reload is off for this document."
                : "This file changed on disk. Auto-reload is off for this document."
            isHidden = false
        }
    }

    private func configure() {
        wantsLayer = true
        isHidden = true
        setAccessibilityIdentifier("externalChangeBanner")
        setAccessibilityRole(.group)

        let symbol = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "Warning")
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.image = symbol
        iconView.contentTintColor = .systemOrange
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        iconView.setContentCompressionResistancePriority(.required, for: .horizontal)

        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        messageLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize + 1)
        messageLabel.textColor = .labelColor
        messageLabel.maximumNumberOfLines = 2
        messageLabel.lineBreakMode = .byWordWrapping
        messageLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        messageLabel.setAccessibilityIdentifier("externalChangeBannerMessage")

        reloadButton.translatesAutoresizingMaskIntoConstraints = false
        reloadButton.bezelStyle = .rounded
        reloadButton.controlSize = .small
        reloadButton.target = self
        reloadButton.action = #selector(reloadPressed)
        reloadButton.setContentHuggingPriority(.required, for: .horizontal)
        reloadButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        reloadButton.setAccessibilityIdentifier("externalChangeReloadButton")

        dismissButton.translatesAutoresizingMaskIntoConstraints = false
        dismissButton.bezelStyle = .rounded
        dismissButton.controlSize = .small
        dismissButton.target = self
        dismissButton.action = #selector(dismissPressed)
        dismissButton.setContentHuggingPriority(.required, for: .horizontal)
        dismissButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        dismissButton.setAccessibilityIdentifier("externalChangeDismissButton")

        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.boxType = .separator

        addSubview(iconView)
        addSubview(messageLabel)
        addSubview(reloadButton)
        addSubview(dismissButton)
        addSubview(separator)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            iconView.centerYAnchor.constraint(equalTo: messageLabel.centerYAnchor),

            messageLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            messageLabel.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            messageLabel.bottomAnchor.constraint(equalTo: separator.topAnchor, constant: -8),

            reloadButton.leadingAnchor.constraint(greaterThanOrEqualTo: messageLabel.trailingAnchor, constant: 12),
            reloadButton.centerYAnchor.constraint(equalTo: messageLabel.centerYAnchor),

            dismissButton.leadingAnchor.constraint(equalTo: reloadButton.trailingAnchor, constant: 6),
            dismissButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            dismissButton.centerYAnchor.constraint(equalTo: messageLabel.centerYAnchor),

            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @objc private func reloadPressed() {
        onReload?()
    }

    @objc private func dismissPressed() {
        onDismiss?()
    }
}
