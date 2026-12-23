// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import TestingUtilities
@testable import MacGlanzUI

/// The System Junk model on fakes only: an in-memory file tree, a spy Trash and in-memory
/// history, so no real file is ever touched.
@MainActor
struct JunkFixture {
    static let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    let trash: SpyTrashService
    let history = InMemoryHistoryStore()
    let trashInspector: StubTrashInspector
    let trashOpener = SpyTrashOpener()
    let filePresenter = SpyFilePresenter()
    let ignoreStore: InMemoryIgnoreListStore
    let preferences: InMemoryPreferencesStore
    let managed: ManagedConfig?
    let relauncher = SpyRelauncher()
    let spaceMapBuilder: StubSpaceMapBuilder
    let volumes: StubVolumes
    let duplicateFinder: StubDuplicateFinder
    let appIndex: StubAppIndex
    let leftoverLocator: StubLeftoverLocator
    let runningApps: SpyRunningApps
    let orphanFinder: StubOrphanFinder
    let loginItems: StubLoginItems
    let loginSettings = SpyLoginItemSettings()
    let health: StubHealth
    let maintenance: StubMaintenance
    let clipboard = SpyClipboard()
    let processes: StubProcesses
    let appQuitter = SpyAppQuitter()
    let cpuLoad: StubCPULoad
    let browserData: StubBrowserData
    let permissions: StubPermissions
    let shredder = SpyShredder()
    let audit = SpyAuditLog()
    let auditRenderer = StubAuditReportRenderer()
    let recentItems: StubRecentItemsClearer
    let networkActivity: StubNetworkSampler
    let agentLoginItem: StubAgentLoginItem
    let power: StubPowerState
    let notifier = SpyNotifier()
    let approvals = StubApprovalBridge()
    let cloudAnalyzer: (any CloudStorageAnalyzing)?
    let cloudEvictor: (any CloudEvicting)?
    let similarPhotoFinder: (any SimilarPhotoFinding)?
    let items: [ScanItem]
    /// Replaces the stub scanner, e.g. with a `BlockingScanner` for cancellation tests.
    let scanner: (any Scanning)?
    let diskIndex: any DiskIndexing
    let snapshotStore: InMemorySnapshotStore?
    let snapshotCapturer: (any SnapshotCapturing)?
    let now: Date

    static func item(_ path: String, _ size: Int64, _ rule: String, skipReason: SkipReason? = nil) -> ScanItem {
        ScanItem(
            path: URL(filePath: path), size: size, category: .systemJunk, ruleID: rule, skipReason: skipReason,
            fileID: MockFileStore.identity(forPath: path)
        )
    }

    /// Two Xcode items (checked by default) and one Safari item (unchecked by default).
    static let defaultItems = [
        item("/Users/test/Library/Developer/Xcode/DerivedData/App-abc", 3_000, "xcode.derived-data"),
        item("/Users/test/Library/Developer/Xcode/Archives/Old.xcarchive", 1_000, "xcode.archives"),
        item("/Users/test/Library/Caches/com.apple.Safari/Cache.db", 500, "safari.cache")
    ]

    init(
        items: [ScanItem] = Self.defaultItems, trash: SpyTrashService = SpyTrashService(),
        trashSize: Int64? = 0, scanner: (any Scanning)? = nil, diskIndex: any DiskIndexing = StubDiskIndex(),
        now: Date = Date(timeIntervalSince1970: 1_800_000_000),
        ignoreStore: InMemoryIgnoreListStore = InMemoryIgnoreListStore(),
        preferences: InMemoryPreferencesStore = InMemoryPreferencesStore(), managed: ManagedConfig? = nil,
        spaceMapBuilder: StubSpaceMapBuilder = StubSpaceMapBuilder([]), volumes: StubVolumes = StubVolumes(),
        duplicateFinder: StubDuplicateFinder = StubDuplicateFinder(DuplicateResult(groups: [], warnings: [])),
        appIndex: StubAppIndex = StubAppIndex([]), leftoverLocator: StubLeftoverLocator = StubLeftoverLocator([:]),
        runningApps: SpyRunningApps = SpyRunningApps(), orphanFinder: StubOrphanFinder = StubOrphanFinder([]),
        loginItems: StubLoginItems = StubLoginItems(),
        health: StubHealth = StubHealth(HealthStatus(osVersion: "26.0", disk: nil, memory: nil, battery: nil)),
        maintenance: StubMaintenance = StubMaintenance(), processes: StubProcesses = StubProcesses(),
        cpuLoad: StubCPULoad = StubCPULoad(),
        browserData: StubBrowserData = StubBrowserData(), permissions: StubPermissions = StubPermissions(),
        power: StubPowerState = StubPowerState(),
        recentItems: StubRecentItemsClearer = StubRecentItemsClearer(),
        networkActivity: StubNetworkSampler = StubNetworkSampler(),
        agentLoginItem: StubAgentLoginItem = StubAgentLoginItem(),
        snapshotStore: InMemorySnapshotStore? = nil,
        snapshotCapturer: (any SnapshotCapturing)? = nil,
        cloudAnalyzer: (any CloudStorageAnalyzing)? = nil, cloudEvictor: (any CloudEvicting)? = nil,
        similarPhotoFinder: (any SimilarPhotoFinding)? = nil
    ) {
        self.power = power
        self.recentItems = recentItems
        self.networkActivity = networkActivity
        self.agentLoginItem = agentLoginItem
        self.permissions = permissions
        self.browserData = browserData
        self.cpuLoad = cpuLoad
        self.processes = processes
        self.maintenance = maintenance
        self.health = health
        self.loginItems = loginItems
        self.orphanFinder = orphanFinder
        self.appIndex = appIndex
        self.leftoverLocator = leftoverLocator
        self.runningApps = runningApps
        self.duplicateFinder = duplicateFinder
        self.spaceMapBuilder = spaceMapBuilder
        self.volumes = volumes
        self.ignoreStore = ignoreStore
        self.preferences = preferences
        self.managed = managed
        self.items = items
        self.now = now
        self.scanner = scanner
        self.diskIndex = diskIndex
        self.snapshotStore = snapshotStore
        self.snapshotCapturer = snapshotCapturer
        self.cloudAnalyzer = cloudAnalyzer
        self.cloudEvictor = cloudEvictor
        self.similarPhotoFinder = similarPhotoFinder
        self.trash = trash
        self.trashInspector = StubTrashInspector(size: trashSize)
    }

    func rules() throws -> RuleSet {
        let make = { (id: String, summary: String, source: String, root: String) in
            try PathRule(
                id: id, summary: summary, safety: .safe, rootPath: root, pattern: "**",
                source: source, homeDirectory: Self.home
            )
        }
        return RuleSet(rules: [
            try make("xcode.derived-data", "Xcode build products", "xcode", "~/Library/Developer/Xcode/DerivedData"),
            try make("xcode.archives", "Old Xcode archives", "xcode", "~/Library/Developer/Xcode/Archives"),
            try make("safari.cache", "Safari cache", "browsers", "~/Library/Caches/com.apple.Safari"),
            try make("tmp.private-tmp", "Temporary files in /private/tmp", "tmp", "/tmp")
        ])
    }

    /// Set to make the App Store edition's folder grants (SPEC-023).
    var folderGrants: FolderGrantStore?

    func makeModel() throws -> AppModel {
        let fileSystem = MockFileStore()
        for item in items { fileSystem.addFile(PathMath.path(of: item.path), size: item.size) }
        let cleaner = Cleaner.testing(
            trash: trash, history: history, fileSystem: fileSystem, ignore: ignoreStore, homeDirectory: Self.home, audit: audit
        )
        let settings = ManagedPreferencesStore(base: preferences, managed: managed)
        let services = AppServices(
            smartScanner: scanner ?? StubScanner(items: items), cleaner: cleaner, junkRules: try rules(),
            history: history, trashInspector: trashInspector, trashOpener: trashOpener, homeDirectory: Self.home,
            filePresenter: filePresenter, ignoreStore: ignoreStore,
            preferences: settings, managedSettings: settings,
            relauncher: relauncher, spaceMapBuilder: spaceMapBuilder, volumes: volumes,
            duplicateFinder: duplicateFinder, appIndex: appIndex, leftoverLocator: leftoverLocator,
            runningApps: runningApps, orphanFinder: orphanFinder,
            loginItems: loginItems, loginItemSettings: loginSettings,
            health: health, maintenance: maintenance, clipboard: clipboard,
            processes: processes, appQuitter: appQuitter, cpuLoad: cpuLoad,
            browserData: browserData,
            permissions: permissions, shredder: shredder, audit: audit,
            power: power, notifier: notifier, clock: MockClock(now),
            diskIndex: diskIndex, approvals: approvals, recentItems: recentItems,
            restrictions: CleanRestrictions(managed: managed),
            snapshotStore: snapshotStore, snapshotCapturer: snapshotCapturer,
            appVersion: "9.9-test", auditRenderer: auditRenderer,
            networkActivity: networkActivity, agentLoginItem: agentLoginItem,
            cloudAnalyzer: cloudAnalyzer, cloudEvictor: cloudEvictor, similarPhotoFinder: similarPhotoFinder,
            folderGrants: folderGrants
        )
        return AppModel(services: services)
    }
}
