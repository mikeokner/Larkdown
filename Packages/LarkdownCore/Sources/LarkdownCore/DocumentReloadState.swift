import Foundation

public enum ExternalDiskChangeBanner: Equatable, Sendable {
    case none
    case changedOnDisk(afterLocalEdits: Bool)
}

public enum ExternalDiskChangeAction: Equatable, Sendable {
    case ignore
    case autoReload
    case showBanner(afterLocalEdits: Bool)
    case clearBanner
}

/// Tracks per-document auto-reload state and external disk change notifications.
public struct DocumentReloadState: Equatable, Sendable {
    public private(set) var isAutoReloadEnabled: Bool
    public private(set) var hasLocalEdits: Bool
    public private(set) var lastKnownDiskDigest: Data?
    public private(set) var dismissedDiskDigest: Data?
    public private(set) var banner: ExternalDiskChangeBanner

    public init(
        isAutoReloadEnabled: Bool = true,
        hasLocalEdits: Bool = false,
        lastKnownDiskDigest: Data? = nil,
        dismissedDiskDigest: Data? = nil,
        banner: ExternalDiskChangeBanner = .none
    ) {
        self.isAutoReloadEnabled = isAutoReloadEnabled
        self.hasLocalEdits = hasLocalEdits
        self.lastKnownDiskDigest = lastKnownDiskDigest
        self.dismissedDiskDigest = dismissedDiskDigest
        self.banner = banner
    }

    public mutating func recordLoadedFromDisk(digest: Data?) {
        lastKnownDiskDigest = digest
        dismissedDiskDigest = nil
        banner = .none
    }

    public mutating func recordSavedToDisk(digest: Data?) {
        lastKnownDiskDigest = digest
        dismissedDiskDigest = nil
        banner = .none
    }

    public mutating func recordLocalEdit() {
        hasLocalEdits = true
        isAutoReloadEnabled = false
    }

    public mutating func setAutoReloadEnabled(_ enabled: Bool, hasUnsavedChanges: Bool) -> ExternalDiskChangeAction {
        isAutoReloadEnabled = enabled
        if enabled && !hasUnsavedChanges && banner != .none {
            return .autoReload
        }
        return .ignore
    }

    public mutating func evaluateDiskChange(newDigest: Data, hasUnsavedChanges: Bool) -> ExternalDiskChangeAction {
        if newDigest == lastKnownDiskDigest {
            if banner != .none {
                banner = .none
                dismissedDiskDigest = nil
                return .clearBanner
            }
            dismissedDiskDigest = nil
            return .ignore
        }

        if isAutoReloadEnabled && !hasUnsavedChanges {
            banner = .none
            dismissedDiskDigest = nil
            return .autoReload
        }

        if dismissedDiskDigest == newDigest {
            return .ignore
        }

        banner = .changedOnDisk(afterLocalEdits: hasLocalEdits)
        return .showBanner(afterLocalEdits: hasLocalEdits)
    }

    public mutating func dismissBanner(currentDiskDigest: Data?) {
        dismissedDiskDigest = currentDiskDigest
        banner = .none
    }

    public mutating func resetForNewURL(diskDigest: Data?) {
        lastKnownDiskDigest = diskDigest
        dismissedDiskDigest = nil
        banner = .none
    }
}
