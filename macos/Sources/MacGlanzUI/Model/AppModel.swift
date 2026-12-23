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
        let health: any HealthChecking
        let diskIndex: any DiskIndexing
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
    public let storage: [StorageSegment]
    public let capacity: Int64
    /// Real startup-disk reading; nil until read or in previews.
    public internal(set) var diskInfo: DiskCapacity?
    /// Real per-category sizes measured after a scan; nil until then.
    public internal(set) var storageCategories: [StorageSegment]?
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
            sampleFiles: files, sampleApps: apps
        )
        self.storage = storage
        self.capacity = capacity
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
        largeFiles.didShred = { [weak self] urls in self?.removeFromLists(urls) }
        folders.didChange = { [weak self] in self?.largeFiles.clear() }
        scheduler.scan = { [weak self] in
            await self?.scan(actor: .schedule)
            return self?.cleanup.junkItems ?? []
        }
        trash.didReturn = { [weak self] in await self?.refreshDiskUsage() }
        pastCleans.didUndo = { [weak self] id, failures in await self?.didUndo(id, failures: failures) }
        session.didClean = { [weak self] operation in
            self?.finishCleaning(operation)
            await self?.trash.refreshTrashSize()
        }
    }

    // MARK: - Disk usage

    /// Real used space when the disk was read; otherwise the sample segments.
    public var usedSpace: Int64 {
        if let diskInfo { return max(0, diskInfo.total - diskInfo.available) }
        return storage.reduce(0) { $0 + $1.size }
    }

    /// Real free space when the disk was read; otherwise derived from the sample capacity.
    public var freeSpace: Int64 {
        if let diskInfo { return diskInfo.available }
        return max(0, capacity - usedSpace)
    }

    /// Real total capacity when the disk was read; otherwise the sample capacity.
    public var diskCapacity: Int64 {
        if let diskInfo { return diskInfo.total }
        return capacity
    }

    /// Reads the real startup-disk usage off the main thread.
    public func refreshDiskUsage() async {
        guard let health = dependencies?.health else { return }
        diskInfo = await Task.detached { health.status().disk }.value
    }

    /// The storage segments to show: real categories after a scan; before it, the preview
    /// segments scaled to the real used space, so the bar is full and colored instead of a
    /// mostly gray track on disks larger than the preview.
    public var effectiveStorage: [StorageSegment] {
        if let storageCategories { return storageCategories }
        guard let diskInfo, diskInfo.total > 0 else { return storage }
        let previewTotal = storage.reduce(0) { $0 + $1.size }
        guard previewTotal > 0 else { return storage }
        let scale = Double(max(0, diskInfo.total - diskInfo.available)) / Double(previewTotal)
        return storage.map { StorageSegment(id: $0.id, title: $0.title, size: Int64(Double($0.size) * scale), color: $0.color) }
    }

    /// Measures the well-known top-level categories of the startup volume, off the main thread.
    /// Called after a scan so the Smart Scan storage bar shows real numbers.
    public func computeStorageCategories() async {
        guard let dependencies else { return }
        let home = dependencies.homeDirectory
        let index = dependencies.diskIndex
        let categories = await Task.detached {
            StorageMeasurer.measureCategories(home: home, index: index)
        }.value
        storageCategories = categories
    }

    /// Folder paths and labels for the storage breakdown, in display order.
    static func categoryFolders(home: URL) -> [StorageMeasurer.CategoryFolder] {
        StorageMeasurer.categoryFolders(home: home)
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
        case .moveOrphansToTrash: applications.startMovingOrphansToTrash()
        case .quitProcess(let pid): performance.quitProcess(pid: pid)
        case .clearBrowserData: privacy.startClearingBrowserData()
        case .clearRecentItems: privacy.clearRecentItems()
        case let .shredFile(path, confirmedOnce): largeFiles.confirmShred(path: path, confirmedOnce: confirmedOnce)
        case .uninstall: applications.startUninstallingSelectedApp()
        }
    }

    public func cancelConfirmation() {
        pendingConfirmation = nil
    }
}
