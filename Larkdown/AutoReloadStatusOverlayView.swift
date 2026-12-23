import AppKit

final class AutoReloadStatusOverlayView: NSView {
    private final class TimerHolder {
        var workItem: DispatchWorkItem?

        func cancel() {
            workItem?.cancel()
            workItem = nil
        }

        deinit {
            cancel()
        }
    }

    private let displayDuration: TimeInterval
    private let fadeDuration: TimeInterval
    private let label = NSTextField(labelWithString: "✓ loaded latest changes")
    private let timerHolder = TimerHolder()
    private var presentationGeneration = 0

    private static let statusColor = NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(srgbRed: 0.32, green: 0.85, blue: 0.48, alpha: 1.0)
        }
        return NSColor(srgbRed: 0.09, green: 0.48, blue: 0.21, alpha: 1.0)
    }

    init(displayDuration: TimeInterval = 8.0, fadeDuration: TimeInterval = 0.6) {
        self.displayDuration = displayDuration
        self.fadeDuration = fadeDuration
        super.init(frame: .zero)
        configure()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override var wantsUpdateLayer: Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.90).cgColor
            layer?.borderColor = Self.statusColor.withAlphaComponent(0.30).cgColor
        }
    }

    func show() {
        presentationGeneration += 1
        let generation = presentationGeneration
        timerHolder.cancel()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            animator().alphaValue = 1
        }
        alphaValue = 1
        isHidden = false

        let workItem = DispatchWorkItem { [weak self] in
            guard let self, self.presentationGeneration == generation else {
                return
            }
            let duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : self.fadeDuration
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = duration
                self.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.presentationGeneration == generation else {
                        return
                    }
                    self.isHidden = true
                }
            })
        }
        timerHolder.workItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + displayDuration, execute: workItem)
    }

    func hideImmediately() {
        presentationGeneration += 1
        timerHolder.cancel()
        alphaValue = 0
        isHidden = true
    }

    private func configure() {
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.borderWidth = 0.5
        alphaValue = 0
        isHidden = true
        setAccessibilityIdentifier("autoReloadStatusOverlay")
        setAccessibilityRole(.group)

        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        label.textColor = Self.statusColor
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        label.setAccessibilityIdentifier("autoReloadStatusLabel")

        addSubview(label)

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5)
        ])
    }
}
