import Foundation
import Testing
@testable import LarkdownCore

struct DocumentReloadStateTests {
    private let digestA = Data([0x01, 0x02])
    private let digestB = Data([0x03, 0x04])
    private let digestC = Data([0x05, 0x06])

    @Test func defaultsToAutoReloadEnabledWithNoBanner() {
        let state = DocumentReloadState()

        #expect(state.isAutoReloadEnabled)
        #expect(!state.hasLocalEdits)
        #expect(state.banner == .none)
    }

    @Test func autoReloadsUneditedDocumentWhenDiskDigestChanges() {
        var state = DocumentReloadState()
        state.recordLoadedFromDisk(digest: digestA)

        let sameAction = state.evaluateDiskChange(newDigest: digestA, hasUnsavedChanges: false)
        #expect(sameAction == .ignore)

        let changedAction = state.evaluateDiskChange(newDigest: digestB, hasUnsavedChanges: false)
        #expect(changedAction == .autoReload)
        #expect(state.banner == .none)
    }

    @Test func localEditDisablesAutoReloadAndShowsAfterLocalEditsBanner() {
        var state = DocumentReloadState()
        state.recordLoadedFromDisk(digest: digestA)
        state.recordLocalEdit()

        #expect(state.hasLocalEdits)
        #expect(!state.isAutoReloadEnabled)

        let action = state.evaluateDiskChange(newDigest: digestB, hasUnsavedChanges: true)
        #expect(action == .showBanner(afterLocalEdits: true))
        #expect(state.banner == .changedOnDisk(afterLocalEdits: true))
    }

    @Test func manualDisableShowsNonEditBannerAndReenablingTriggersReloadWhenClean() {
        var state = DocumentReloadState()
        state.recordLoadedFromDisk(digest: digestA)

        let disableAction = state.setAutoReloadEnabled(false, hasUnsavedChanges: false)
        #expect(disableAction == .ignore)
        #expect(!state.isAutoReloadEnabled)

        let diskChangeAction = state.evaluateDiskChange(newDigest: digestB, hasUnsavedChanges: false)
        #expect(diskChangeAction == .showBanner(afterLocalEdits: false))
        #expect(state.banner == .changedOnDisk(afterLocalEdits: false))

        let reenableDirtyAction = state.setAutoReloadEnabled(true, hasUnsavedChanges: true)
        #expect(reenableDirtyAction == .ignore)

        let reenableCleanAction = state.setAutoReloadEnabled(true, hasUnsavedChanges: false)
        #expect(reenableCleanAction == .autoReload)
    }

    @Test func dismissSuppressesSameDigestUntilFurtherDiskChange() {
        var state = DocumentReloadState()
        state.recordLoadedFromDisk(digest: digestA)
        state.recordLocalEdit()

        #expect(state.evaluateDiskChange(newDigest: digestB, hasUnsavedChanges: true) == .showBanner(afterLocalEdits: true))
        state.dismissBanner(currentDiskDigest: digestB)
        #expect(state.banner == .none)

        #expect(state.evaluateDiskChange(newDigest: digestB, hasUnsavedChanges: true) == .ignore)
        #expect(state.evaluateDiskChange(newDigest: digestC, hasUnsavedChanges: true) == .showBanner(afterLocalEdits: true))
    }

    @Test func revertingBackToLastKnownDiskDigestClearsBanner() {
        var state = DocumentReloadState()
        state.recordLoadedFromDisk(digest: digestA)
        state.recordLocalEdit()

        #expect(state.evaluateDiskChange(newDigest: digestB, hasUnsavedChanges: true) == .showBanner(afterLocalEdits: true))
        #expect(state.evaluateDiskChange(newDigest: digestA, hasUnsavedChanges: true) == .clearBanner)
        #expect(state.banner == .none)
    }

    @Test func savingAndURLResetClearBannerAndUpdateKnownDigest() {
        var state = DocumentReloadState()
        state.recordLoadedFromDisk(digest: digestA)
        state.recordLocalEdit()
        _ = state.evaluateDiskChange(newDigest: digestB, hasUnsavedChanges: true)

        state.recordSavedToDisk(digest: digestC)
        #expect(state.lastKnownDiskDigest == digestC)
        #expect(state.banner == .none)
        #expect(!state.isAutoReloadEnabled)

        _ = state.evaluateDiskChange(newDigest: digestA, hasUnsavedChanges: false)
        #expect(state.banner == .changedOnDisk(afterLocalEdits: true))

        state.resetForNewURL(diskDigest: digestA)
        #expect(state.lastKnownDiskDigest == digestA)
        #expect(state.banner == .none)
    }
}
