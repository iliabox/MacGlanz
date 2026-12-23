// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import Observation
import SwiftUI

/// Where the scan is. Without services (previews) only `idle` is reachable.
public enum ScanPhase: Equatable, Sendable {
    case idle
    case scanning(progress: Double)
    case finished(reclaimable: Int64)
}

/// A pending confirmation for a destructive action (REQ-UI-06).
public struct PendingConfirmation: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case cleanJunk
        case moveFilesToTrash
        /// A box on the Space Map, by path (owner decision: Move to Trash from the map).
        case moveSpaceItemToTrash(path: String)
        /// Every marked duplicate copy (SPEC-006).
        case moveDuplicatesToTrash
        /// Every marked similar-photo copy (SPEC-017 REQ-PHO-04).
        case moveSimilarPhotosToTrash
        /// Every checked leftover of a removed app (SPEC-007 REQ-APP-04).
        case moveOrphansToTrash
        /// A regular app, quit the normal way (SPEC-008 owner decision 2A).
        case quitProcess(pid: Int32)
        /// The checked browser data goes to the Trash (SPEC-009 REQ-PRV-02).
        case clearBrowserData
        /// The recent-items lists; changes macOS settings directly, not undoable (REQ-PRV-03).
        case clearRecentItems
        /// One file, permanently: asked twice (SPEC-001 REQ-SAF-06, owner decision 4A).
        case shredFile(path: String, confirmedOnce: Bool)
        case uninstall(appID: InstalledApp.ID)
    }

    public let kind: Kind
    public let title: String
    public let message: String
    public let confirmTitle: String
    public let isDestructive: Bool

    public var id: String { title }
}

/// Where the last clean is (SPEC-004 REQ-JNK-04: progress, then a final report with Undo).
public enum CleanPhase: Equatable, Sendable {
    case idle
    case cleaning(progress: Double)
    case finished(CleanOperation)
    case undone(failures: Int)
}

/// The window's coordinator (SPEC-024 REQ-SOL-06): which section shows, the scan, and what one
/// screen's action means for the others. Each screen's state is in its own model. Without
/// `services` (previews) the screens show `PreviewData`.
@MainActor
@Observable
public final class AppModel {
    /// What the coordinator itself uses.
    struct Dependencies {
        let scanner: any Scanning
        let cleaner: any Cleaning
        let ignoreStore: any IgnoreListStore
        let filePresenter: any FilePresenting
        let homeDirectory: URL
    }

    public var selection: AppSection? = .smartScan
    public internal(set) var scanPhase: ScanPhase = .idle {
        didSet { screens.session.isScanning = isScanning }
    }
    /// The running scan started by `startScan()`, so it can be stopped.
    var scanTask: Task<Void, Never>?
    /// Every screen's model; `AppModel+Screens.swift` names them.
    let screens: ScreenModels
    let dependencies: Dependencies?
    let events: EventLog

    /// Real app: `AppModel(services:)` takes its junk categories from the rules.
    /// Previews and tests: no services, sample data.
    public init(
        services: AppServices? = nil,
        junk: [JunkCategory]? = nil,
        files: [LargeFile] = PreviewData.files,
        apps: [InstalledApp] = PreviewData.apps,
        storage: [StorageSegment] = PreviewData.storage,
        capacity: Int64 = PreviewData.capacity
    ) {
        dependencies = services.map { .init($0) }
        events = EventLog(audit: services?.records.audit, clock: services?.clock ?? SystemClock())
        screens = ScreenModels(
            services: services,
            junk: junk ?? services.map { JunkCategory.categories(for: $0.cleaning.junkRules) } ?? PreviewData.junk,
            sampleFiles: files, sampleApps: apps, storage: storage, capacity: capacity
        )
        connectScreens()
    }

    /// The one way the sidebar and the ⌘1–⌘9 shortcuts switch sections (REQ-UI-10).
    public func select(_ section: AppSection) {
        selection = section
    }

    /// What one screen's action means for the others.
    private func connectScreens() {
        storageMap.didIgnore = { [weak self] in self?.applyIgnoreList() }
        largeFiles.didIgnore = { [weak self] in self?.applyIgnoreList() }
        shredder.didShred = { [weak self] urls in self?.removeFromLists(urls) }
        folders.didChange = { [weak self] in self?.largeFiles.clear() }
        scheduler.scan = { [weak self] in
            await self?.scan(actor: .schedule)
            return self?.cleanup.junkItems ?? []
        }
        trash.didReturn = { [weak self] in await self?.disk.refreshDiskUsage() }
        pastCleans.didUndo = { [weak self] id, failures in await self?.didUndo(id, failures: failures) }
        session.didClean = { [weak self] operation in
            self?.finishCleaning(operation)
            await self?.trash.refreshTrashSize()
        }
    }

    /// Small trailing text for a sidebar row, if any.
    public func badge(for section: AppSection) -> String? {
        switch section {
        case .cleanup: cleanup.totalJunkSize.byteString
        case .storage: "\(largeFiles.files.count)"
        case .applications: "\(applications.apps.count)"
        default: nil
        }
    }

    // MARK: - Confirmation

    /// Performs the confirmed action.
    public func confirm(_ confirmation: PendingConfirmation) {
        pendingConfirmation = nil
        switch confirmation.kind {
        case .cleanJunk: cleanup.startCleaningSelectedJunk()
        case .moveFilesToTrash: largeFiles.startMovingSelectedFilesToTrash()
        case .moveSpaceItemToTrash(let path): storageMap.startMovingSpaceItemToTrash(path: path)
        case .moveDuplicatesToTrash: duplicates.startMovingDuplicatesToTrash()
        case .moveSimilarPhotosToTrash: similarPhotos.startMovingSimilarPhotosToTrash()
        case .moveOrphansToTrash: orphans.startMovingOrphansToTrash()
        case .quitProcess(let pid): performance.quitProcess(pid: pid)
        case .clearBrowserData: privacy.startClearingBrowserData()
        case .clearRecentItems: privacy.clearRecentItems()
        case let .shredFile(path, confirmedOnce): shredder.confirmShred(path: path, confirmedOnce: confirmedOnce)
        case .uninstall: applications.startUninstallingSelectedApp()
        }
    }

    public func cancelConfirmation() {
        pendingConfirmation = nil
    }
}
