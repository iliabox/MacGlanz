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

/// UI state for the whole window. With `services` the System Junk flow is real (SPEC-004);
/// the other modules still show `PreviewData` and name the spec that will fill them in.
@MainActor
@Observable
public final class AppModel {
    public var selection: AppSection? = .smartScan

    /// The one way the sidebar and the ⌘1–⌘9 shortcuts switch sections (REQ-UI-10).
    public func select(_ section: AppSection) {
        selection = section
    }
    public internal(set) var scanPhase: ScanPhase = .idle {
        didSet { session.isScanning = isScanning }
    }
    /// The shared way to the Trash; the properties below show it to the screens.
    public let session: CleanSession
    public let activityLog: ActivityModel
    public let privacy: PrivacyModel
    public let performance: PerformanceModel
    public let cloud: CloudModel
    public let similarPhotos: SimilarPhotosModel
    public internal(set) var cleanPhase: CleanPhase {
        get { session.phase }
        set { session.phase = newValue }
    }
    public var junkSelection: Set<JunkCategory.ID>
    public var fileSelection: Set<LargeFile.ID> = []
    public var fileFilter: FileFilter = .all
    public var selectedAppID: InstalledApp.ID?
    public var pendingConfirmation: PendingConfirmation? {
        get { session.pendingConfirmation }
        set { session.pendingConfirmation = newValue }
    }
    /// The language picked in Settings; `launchLanguage` is the one this run started with.
    public internal(set) var language: AppLanguage = .system
    let launchLanguage: AppLanguage
    public internal(set) var isDryRun: Bool {
        get { session.isDryRun }
        set { session.isDryRun = newValue }
    }
    /// The Space Map (SPEC-005): which disk, the built map and the folders opened in it.
    public internal(set) var spaceMapTargetID: SpaceMapTarget.ID?
    public internal(set) var spaceMapPhase: SpaceMapPhase = .idle
    public internal(set) var spaceMap: SpaceMap?
    /// Folders opened below the map's root, outermost first.
    public internal(set) var spaceMapTrail: [SpaceNode] = []
    public internal(set) var spaceMapWarnings: [String] = []
    /// Duplicates (SPEC-006): the groups found, the copy kept in each and the copies marked for
    /// the Trash. Nothing is marked until the person marks it.
    public internal(set) var duplicatePhase: DuplicatePhase = .idle
    public internal(set) var duplicateGroups: [DuplicateGroup] = []
    public internal(set) var duplicateWarnings: [String] = []
    /// Group id → path of the copy kept, when it is not the group's first.
    var duplicateKeepers: [String: String] = [:]
    /// Copies the person marked, by path. Empty right after a search.
    var markedDuplicates: Set<String> = []

    public internal(set) var junk: [JunkCategory]
    /// Items found by the last scan; each belongs to the category whose rules found it.
    public internal(set) var junkItems: [ScanItem] = []
    /// Items the user unchecked in the review table; they stay where they are.
    public internal(set) var excludedJunkItems: Set<ScanItem.ID> = []
    /// Ignored paths for Settings, with `~` for the home folder (REQ-SAF-03).
    public internal(set) var ignoredPaths: [String] = []
    /// Large & old files found by the last scan (SPEC-005); `files` shows them.
    public internal(set) var largeFileItems: [ScanItem] = []
    public internal(set) var scanWarnings: [String] {
        get { session.warnings }
        set { session.warnings = newValue }
    }
    /// Past clean operations, newest first (History screen).
    public internal(set) var history: [CleanOperation] = []
    /// Bytes in the Trash; nil until measured or when it cannot be read.
    public internal(set) var trashSize: Int64?
    /// Bumped on every Trash re-check, so views re-evaluate `canUndo` even when the Trash
    /// was emptied outside the app (e.g. in Finder while MacGlanz stayed open).
    public internal(set) var trashRevision = 0
    /// App-activation observer; stored on the class because extensions cannot hold stored properties.
    var activationObserver: NSObjectProtocol?
    public internal(set) var files: [LargeFile]
    public internal(set) var apps: [InstalledApp]
    /// Applications (SPEC-007): what the index found, the selected app's leftovers and the ones unchecked.
    var appInfos: [AppInfo] = []
    public internal(set) var selectedAppLeftovers: [Leftover] = []
    var uncheckedLeftovers: Set<String> = []
    var hasLoadedApps = false
    /// Leftovers of removed apps: found on request, nothing checked at first (owner decision 8A).
    public internal(set) var orphanPhase: OrphanPhase = .idle
    public internal(set) var orphans: [Orphan] = []
    var checkedOrphanPaths: Set<String> = []
    /// Login items (REQ-APP-05), read when the tab opens.
    public internal(set) var loginItems: [LoginItem] = []
    /// The menu bar item (SPEC-010): shown only when turned on; the last processor reading.
    public internal(set) var showsMenuBarItem = false
    public internal(set) var cpuPercent: Double?
    /// The last network throughput reading for the menu bar item (REQ-MBA-02).
    public internal(set) var networkBytesPerSecond: Int64?
    /// The agent's start-at-login switch (REQ-MBA-05) and its last activation error, if any.
    public internal(set) var agentStartsAtLogin = false
    public internal(set) var agentLoginItemError: String?
    /// The Shredder is shown only when turned on in Settings; the last shred's error, if any.
    public internal(set) var allowsShredding = false
    public internal(set) var shredError: String?
    /// The schedule as stored; a postponed run is logged once (SPEC-013).
    public internal(set) var schedule = ScheduleSettings()
    var loggedPostponedRun = false
    /// True when the last scheduled run caught up a run missed while the Mac was asleep (§6).
    public internal(set) var lastScheduledRunWasCatchUp = false
    @ObservationIgnored var scheduleTask: Task<Void, Never>?
    /// An AI agent's destructive action waiting for the human (SPEC-016 §5), shown in the menu bar.
    public internal(set) var pendingAgentRequest: PendingAgentRequest?
    /// True once the person approved it: only then its code is shown.
    public internal(set) var isAgentRequestApproved = false
    /// Why the last Approve or Cancel did not reach the agent.
    public internal(set) var agentDecisionError: String?
    @ObservationIgnored var agentApprovalTask: Task<Void, Never>?
    @ObservationIgnored var lastNotifiedAgentCode: String?
    public let storage: [StorageSegment]
    public let capacity: Int64
    /// Real startup-disk reading; nil until read or in previews.
    public internal(set) var diskInfo: DiskCapacity?
    /// Real per-category sizes measured after a scan; nil until then.
    public internal(set) var storageCategories: [StorageSegment]?
    /// Disk snapshots, newest first (SPEC-015); empty until the first snapshot is stored.
    public internal(set) var diskSnapshots: [DiskSnapshot] = []
    /// Which two snapshots the Changes view diffs, as indices into `diskSnapshots` (older, newer).
    /// The App Store edition's chosen folders (SPEC-023), newest last; empty in the regular edition.
    public internal(set) var folderRows: [FolderRow] = []
    public var changesOlderIndex = 1
    public var changesNewerIndex = 0

    let services: AppServices?
    /// The running scan started by `startScan()`, so it can be stopped.
    var scanTask: Task<Void, Never>?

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
        let junk = junk ?? services.map { JunkCategory.categories(for: $0.junkRules) } ?? PreviewData.junk
        self.services = services
        let events = EventLog(audit: services?.audit, clock: services?.clock ?? SystemClock())
        let session = CleanSession(cleaner: services?.cleaner, isDryRun: services?.preferences.dryRun ?? false)
        self.session = session
        self.privacy = PrivacyModel(session: session, events: events, services.map {
            PrivacyModel.Dependencies(
                browserData: $0.browserData, runningApps: $0.runningApps, recentItems: $0.recentItems, permissions: $0.permissions
            )
        })
        self.performance = PerformanceModel(session: session, events: events, services.map {
            PerformanceModel.Dependencies(
                health: $0.health, maintenance: $0.maintenance, clipboard: $0.clipboard, processes: $0.processes,
                appQuitter: $0.appQuitter
            )
        })
        self.cloud = CloudModel(events: events, services.map {
            CloudModel.Dependencies(analyzer: $0.cloudAnalyzer, evictor: $0.cloudEvictor, homeDirectory: $0.homeDirectory)
        })
        self.similarPhotos = SimilarPhotosModel(session: session, services.map {
            SimilarPhotosModel.Dependencies(finder: $0.similarPhotoFinder, grants: $0.folderGrants)
        })
        self.activityLog = ActivityModel(services.map {
            ActivityModel.Dependencies(
                audit: $0.audit, renderer: $0.auditRenderer, appVersion: $0.appVersion, rules: $0.junkRules, clock: $0.clock
            )
        })
        self.folderRows = services?.folderGrants.map(Self.rows(of:)) ?? []
        let language = services?.preferences.language ?? .system
        self.launchLanguage = language
        self.language = language
        self.showsMenuBarItem = services?.preferences.showsMenuBarItem ?? false
        self.agentStartsAtLogin = services?.preferences.agentStartsAtLogin ?? false
        self.allowsShredding = services?.preferences.allowsShredding ?? false
        self.schedule = services?.preferences.schedule ?? ScheduleSettings()
        self.junk = junk
        // The real app shows only what the scan finds; previews show sample files.
        self.files = services == nil ? files : []
        // The real app lists what is installed; previews show sample apps.
        self.apps = services == nil ? apps : []
        self.storage = storage
        self.capacity = capacity
        self.junkSelection = Set(junk.filter(\.selectedByDefault).map(\.id))
        self.selectedAppID = apps.first?.id
        refreshIgnoredPaths()
        session.didClean = { [weak self] operation in
            self?.finishCleaning(operation)
            await self?.refreshTrashSize()
        }
    }

    // MARK: - Derived values

    public var totalJunkSize: Int64 { junk.reduce(0) { $0 + $1.size } }

    public var selectedJunkSize: Int64 {
        junk.filter { junkSelection.contains($0.id) }.reduce(0) { $0 + $1.size }
    }

    public var allJunkSelected: Bool { junkSelection.count == junk.count }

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
        guard let services else { return }
        diskInfo = await Task.detached { services.health.status().disk }.value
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
        guard let services else { return }
        let home = services.homeDirectory
        let index = services.diskIndex
        let categories = await Task.detached {
            StorageMeasurer.measureCategories(home: home, index: index)
        }.value
        storageCategories = categories
    }

    /// Folder paths and labels for the storage breakdown, in display order.
    static func categoryFolders(home: URL) -> [StorageMeasurer.CategoryFolder] {
        StorageMeasurer.categoryFolders(home: home)
    }

    public var visibleFiles: [LargeFile] { files.filter(fileFilter.includes) }

    public var selectedFiles: [LargeFile] { files.filter { fileSelection.contains($0.id) } }

    public var selectedFilesSize: Int64 { selectedFiles.reduce(0) { $0 + $1.size } }

    public var totalFilesSize: Int64 { files.reduce(0) { $0 + $1.size } }

    public var selectedApp: InstalledApp? { apps.first { $0.id == selectedAppID } }

    public var unusedAppsCount: Int { apps.filter(\.isUnused).count }

    /// Small trailing text for a sidebar row, if any.
    public func badge(for section: AppSection) -> String? {
        switch section {
        case .cleanup: totalJunkSize.byteString
        case .storage: "\(files.count)"
        case .applications: "\(apps.count)"
        default: nil
        }
    }

    // MARK: - Selection

    public func isJunkSelected(_ id: JunkCategory.ID) -> Bool { junkSelection.contains(id) }

    public func setJunk(_ id: JunkCategory.ID, selected: Bool) {
        if selected {
            junkSelection.insert(id)
        } else {
            junkSelection.remove(id)
        }
    }

    public func toggleAllJunk() {
        junkSelection = allJunkSelected ? [] : Set(junk.map(\.id))
    }

    // MARK: - Actions

    public func requestCleanJunk() {
        guard selectedJunkSize > 0, !isCleaning else { return }
        // A check moves nothing, so it needs no question.
        if isDryRun { return startCleaningSelectedJunk() }
        pendingConfirmation = PendingConfirmation(
            kind: .cleanJunk,
            title: loc("Clean \(selectedJunkSize.byteString)?"),
            message: loc("Selected items will be moved to the Trash. You can restore them from History."),
            confirmTitle: loc("Move to Trash"),
            isDestructive: false
        )
    }

    public func requestMoveFilesToTrash() {
        guard !fileSelection.isEmpty else { return }
        if isDryRun { return startMovingSelectedFilesToTrash() }
        pendingConfirmation = PendingConfirmation(
            kind: .moveFilesToTrash,
            title: loc("Move \(fileSelection.count) items to the Trash?"),
            message: loc("They will free \(selectedFilesSize.byteString). You can put them back from the Trash."),
            confirmTitle: loc("Move to Trash"),
            isDestructive: false
        )
    }

    /// Performs the confirmed action.
    public func confirm(_ confirmation: PendingConfirmation) {
        pendingConfirmation = nil
        switch confirmation.kind {
        case .cleanJunk: startCleaningSelectedJunk()
        case .moveFilesToTrash: startMovingSelectedFilesToTrash()
        case .moveSpaceItemToTrash(let path): startMovingSpaceItemToTrash(path: path)
        case .moveDuplicatesToTrash: startMovingDuplicatesToTrash()
        case .moveSimilarPhotosToTrash: similarPhotos.startMovingSimilarPhotosToTrash()
        case .moveOrphansToTrash: startMovingOrphansToTrash()
        case .quitProcess(let pid): performance.quitProcess(pid: pid)
        case .clearBrowserData: privacy.startClearingBrowserData()
        case .clearRecentItems: privacy.clearRecentItems()
        case let .shredFile(path, confirmedOnce): confirmShred(path: path, confirmedOnce: confirmedOnce)
        case .uninstall: startUninstallingSelectedApp()
        }
    }

    public func cancelConfirmation() {
        pendingConfirmation = nil
    }
}
