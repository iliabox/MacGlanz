// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// What a clean, an undo, a shred or a new ignore entry means for every screen.
extension AppModel {
    /// The screens that list files (SPEC-024 REQ-SOL-07): a new one is only added here.
    var listings: [any ItemListingFeature] {
        [cleanup, largeFiles, storageMap, duplicates, similarPhotos, applications, orphans, privacy]
    }

    public func startUndoingLastClean() {
        guard dependencies != nil, !session.isScanning, !isCleaning else { return }
        Task { await undoLastClean() }
    }

    /// Puts the last clean back from the Trash, then scans again so the sizes are true.
    public func undoLastClean() async {
        guard let dependencies, case .finished(let operation) = cleanPhase else { return }
        let results = await dependencies.cleaner.undo(operation)
        session.phase = .undone(failures: results.filter { $0.error != nil }.count)
        await pastCleans.loadHistory()
        await smartScan.scan()
        for feature in listings { await feature.itemsRestored() }
    }

    /// A clean undone from History: the banner that showed it says so, and a shown scan runs again.
    func didUndo(_ operationID: CleanOperation.ID, failures: Int) async {
        if case .finished(let shown) = cleanPhase, shown.id == operationID {
            session.phase = .undone(failures: failures)
        }
        if case .finished = smartScan.scanPhase {
            await smartScan.scan()
        }
        await disk.refreshDiskUsage()
    }

    func finishCleaning(_ operation: CleanOperation) async {
        removeFromLists(operation.movedResults.map(\.originalPath))
        cleanup.forget(operation.movedResults.map(\.itemID))
        // A clean from any screen leaves Smart Scan showing what is left, even before a scan.
        smartScan.showRemaining()
        session.phase = .finished(operation)
        await pastCleans.loadHistory()
        Task { await disk.refreshDiskUsage() }
    }

    /// Files that are no longer where they were leave every screen's list, however they went.
    /// The same path can be in several lists (large junk); it leaves all of them.
    func removeFromLists(_ paths: [URL]) {
        for feature in listings { feature.itemsRemoved(paths) }
        if case .finished = smartScan.scanPhase { smartScan.showRemaining() }
    }

    /// Hides everything the ignore list now covers and shows the list again in Settings.
    func applyIgnoreList() {
        guard let ignored = dependencies?.ignoreStore.current else { return }
        largeFiles.hide(ignored)
        cleanup.hide(ignored)
        settings.refreshIgnoredPaths()
    }
}
