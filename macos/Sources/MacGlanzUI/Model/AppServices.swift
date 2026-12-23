// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// The real modules behind the UI, built by the composition root (docs/05 §3).
public struct AppServices: Sendable {
    public let smartScanner: any Scanning
    public let cleaner: any Cleaning
    public let junkRules: RuleSet
    /// Read by the History screen; the Cleaner writes to the same store.
    public let history: any HistoryStore
    /// The Trash is only measured and shown in Finder; MacGlanz never empties it (REQ-JNK-05).
    public let trashInspector: any TrashInspecting
    public let trashOpener: any TrashOpening
    /// Paths inside it are shown with `~`.
    public let homeDirectory: URL
    /// Reveal in Finder and Quick Look.
    public let filePresenter: any FilePresenting
    /// The user's ignore list; scanners and the Cleaner read the same store.
    public let ignoreStore: any IgnoreListStore
    /// Language and dry-run settings.
    public let preferences: any PreferencesStore
    /// Which settings are pinned by the managed config, so Settings can lock them.
    public let managedSettings: any ManagedSettingsReporting
    /// Restarts MacGlanz so a new language applies.
    public let relauncher: any AppRelaunching
    /// Builds the Space Map (SPEC-005 REQ-STO-01).
    public let spaceMapBuilder: any SpaceMapBuilding
    /// The disks the Space Map can show (REQ-STO-04).
    public let volumes: any VolumeListing
    /// Finds duplicate files (SPEC-006).
    public let duplicateFinder: any DuplicateFinding
    /// Installed apps, their leftovers and whether they run (SPEC-007).
    public let appIndex: any AppIndexing
    public let leftoverLocator: any LeftoverLocating
    public let runningApps: any RunningAppControlling
    /// Leftovers of removed apps (REQ-APP-04).
    public let orphanFinder: any OrphanFinding
    /// Login items, read only, and the way to System Settings (REQ-APP-05).
    public let loginItems: any LoginItemListing
    public let loginItemSettings: any LoginItemSettingsOpening
    /// The health check (SPEC-008 REQ-PRF-01).
    public let health: any HealthChecking
    /// Maintenance tasks and the clipboard for administrator commands (SPEC-008).
    public let maintenance: any MaintenanceRunning
    public let clipboard: any ClipboardWriting
    /// Heavy processes and the normal quit for regular apps (SPEC-008 REQ-PRF-04).
    public let processes: any ProcessListing
    public let appQuitter: any AppQuitting
    /// Processor load for the menu bar item (SPEC-010).
    public let cpuLoad: any CPULoadReading
    /// Browser data (SPEC-009 REQ-PRV-01).
    public let browserData: any BrowserDataLocating
    /// Read-only permissions audit (SPEC-009 REQ-PRV-04).
    public let permissions: any PermissionAuditing
    /// The opt-in Shredder (SPEC-001 REQ-SAF-06).
    public let shredder: any FileShredding
    /// The audit log (SPEC-014): written by the model for what the Cleaner does not see.
    public let audit: any AuditLogStore
    /// The schedule (SPEC-013): power state and the one quiet notification per run.
    public let power: any PowerStateReading
    public let notifier: any RunNotifying
    /// The clock that decides which files count as old.
    public let clock: any Clock
    /// Measures folder sizes for the storage breakdown; stubbed in tests.
    public let diskIndex: any DiskIndexing
    /// The local channel on which the MCP server publishes actions waiting for the human (SPEC-016 §5).
    public let approvals: any AgentApprovalBridging
    /// Clears the recent-items lists (SPEC-009 REQ-PRV-03); nil in previews and tests without it.
    public let recentItems: (any RecentItemsClearing)?
    /// What the managed config allows an automatic clean to take (SPEC-022 REQ-SEC-07).
    public let restrictions: CleanRestrictions
    /// Disk snapshots after every completed scan (SPEC-015 REQ-HST-01); nil in previews and tests.
    public let snapshotStore: (any SnapshotStore)?
    public let snapshotCapturer: (any SnapshotCapturing)?
    /// The app's version, for the exported audit report (SPEC-014 REQ-AUD-05).
    public let appVersion: String
    /// Renders the audit report as PDF (SPEC-014 REQ-AUD-05); nil in previews and tests.
    public let auditRenderer: (any AuditReportRendering)?
    /// Network throughput for the menu bar agent (SPEC-010 REQ-MBA-02); nil in previews.
    public let networkActivity: (any NetworkActivitySampling)?
    /// Starts the agent at login when enabled (SPEC-010 REQ-MBA-05); nil in previews.
    public let agentLoginItem: (any AgentLoginItemControlling)?
    /// The loaded plugin rule files, listed in Settings → Rules (SPEC-019 REQ-RUL-11).
    public let rulePlugins: [PluginInfo]
    /// Cloud-storage analysis (SPEC-018); nil in previews.
    public let cloudAnalyzer: (any CloudStorageAnalyzing)?
    /// Evicts one item's local copy via the OS (SPEC-018 REQ-CLD-04); nil in previews.
    public let cloudEvictor: (any CloudEvicting)?
    /// The similar-photos finder (SPEC-017); nil in previews.
    public let similarPhotoFinder: (any SimilarPhotoFinding)?
    /// The folders the person chose; only the App Store edition has them (SPEC-023), else nil.
    public let folderGrants: FolderGrantStore?

    public init(
        smartScanner: any Scanning, cleaner: any Cleaning, junkRules: RuleSet, history: any HistoryStore,
        trashInspector: any TrashInspecting, trashOpener: any TrashOpening, homeDirectory: URL,
        filePresenter: any FilePresenting, ignoreStore: any IgnoreListStore,
        preferences: any PreferencesStore, managedSettings: any ManagedSettingsReporting,
        relauncher: any AppRelaunching,
        spaceMapBuilder: any SpaceMapBuilding, volumes: any VolumeListing, duplicateFinder: any DuplicateFinding,
        appIndex: any AppIndexing, leftoverLocator: any LeftoverLocating, runningApps: any RunningAppControlling,
        orphanFinder: any OrphanFinding, loginItems: any LoginItemListing, loginItemSettings: any LoginItemSettingsOpening,
        health: any HealthChecking, maintenance: any MaintenanceRunning, clipboard: any ClipboardWriting,
        processes: any ProcessListing, appQuitter: any AppQuitting, cpuLoad: any CPULoadReading,
        browserData: any BrowserDataLocating,
        permissions: any PermissionAuditing, shredder: any FileShredding, audit: any AuditLogStore,
        power: any PowerStateReading, notifier: any RunNotifying,
        clock: any Clock = SystemClock(),
        diskIndex: any DiskIndexing,
        approvals: any AgentApprovalBridging,
        recentItems: (any RecentItemsClearing)? = nil,
        restrictions: CleanRestrictions = .none,
        snapshotStore: (any SnapshotStore)? = nil,
        snapshotCapturer: (any SnapshotCapturing)? = nil,
        appVersion: String = "1.0",
        auditRenderer: (any AuditReportRendering)? = nil,
        networkActivity: (any NetworkActivitySampling)? = nil,
        agentLoginItem: (any AgentLoginItemControlling)? = nil,
        rulePlugins: [PluginInfo] = [],
        cloudAnalyzer: (any CloudStorageAnalyzing)? = nil,
        cloudEvictor: (any CloudEvicting)? = nil,
        similarPhotoFinder: (any SimilarPhotoFinding)? = nil,
        folderGrants: FolderGrantStore? = nil
    ) {
        self.folderGrants = folderGrants
        self.smartScanner = smartScanner
        self.cleaner = cleaner
        self.junkRules = junkRules
        self.history = history
        self.trashInspector = trashInspector
        self.trashOpener = trashOpener
        self.homeDirectory = homeDirectory
        self.filePresenter = filePresenter
        self.ignoreStore = ignoreStore
        self.preferences = preferences
        self.managedSettings = managedSettings
        self.relauncher = relauncher
        self.spaceMapBuilder = spaceMapBuilder
        self.volumes = volumes
        self.duplicateFinder = duplicateFinder
        self.appIndex = appIndex
        self.leftoverLocator = leftoverLocator
        self.runningApps = runningApps
        self.orphanFinder = orphanFinder
        self.loginItems = loginItems
        self.loginItemSettings = loginItemSettings
        self.health = health
        self.maintenance = maintenance
        self.clipboard = clipboard
        self.processes = processes
        self.appQuitter = appQuitter
        self.cpuLoad = cpuLoad
        self.browserData = browserData
        self.permissions = permissions
        self.shredder = shredder
        self.audit = audit
        self.power = power
        self.notifier = notifier
        self.clock = clock
        self.diskIndex = diskIndex
        self.approvals = approvals
        self.recentItems = recentItems
        self.restrictions = restrictions
        self.snapshotStore = snapshotStore
        self.snapshotCapturer = snapshotCapturer
        self.appVersion = appVersion
        self.auditRenderer = auditRenderer
        self.networkActivity = networkActivity
        self.agentLoginItem = agentLoginItem
        self.rulePlugins = rulePlugins
        self.cloudAnalyzer = cloudAnalyzer
        self.cloudEvictor = cloudEvictor
        self.similarPhotoFinder = similarPhotoFinder
    }
}
