// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Finding, cleaning, shredding and the Trash.
public struct CleaningModules: Sendable {
    public let smartScanner: any Scanning
    public let cleaner: any Cleaning
    public let junkRules: RuleSet
    /// Read by the History screen; the Cleaner writes to the same store.
    public let history: any HistoryReading
    /// What the managed config allows an automatic clean to take (SPEC-022 REQ-SEC-07).
    public let restrictions: CleanRestrictions
    /// The user's ignore list; scanners and the Cleaner read the same store.
    public let ignoreStore: any IgnoreListStore
    /// The opt-in Shredder (SPEC-001 REQ-SAF-06).
    public let shredder: any FileShredding
    /// The Trash is only measured and shown in Finder; MacGlanz never empties it (REQ-JNK-05).
    public let trashInspector: any TrashInspecting
    public let trashOpener: any TrashOpening

    public init(
        smartScanner: any Scanning,
        cleaner: any Cleaning,
        junkRules: RuleSet,
        history: any HistoryReading,
        restrictions: CleanRestrictions = .none,
        ignoreStore: any IgnoreListStore,
        shredder: any FileShredding,
        trashInspector: any TrashInspecting,
        trashOpener: any TrashOpening
    ) {
        self.smartScanner = smartScanner
        self.cleaner = cleaner
        self.junkRules = junkRules
        self.history = history
        self.restrictions = restrictions
        self.ignoreStore = ignoreStore
        self.shredder = shredder
        self.trashInspector = trashInspector
        self.trashOpener = trashOpener
    }
}

/// What is on the disks: the Space Map, duplicates, photos, cloud folders.
public struct StorageModules: Sendable {
    /// Measures folder sizes for the storage breakdown; stubbed in tests.
    public let diskIndex: any DiskIndexing
    /// Builds the Space Map (SPEC-005 REQ-STO-01).
    public let spaceMapBuilder: any SpaceMapBuilding
    /// The disks the Space Map can show (REQ-STO-04).
    public let volumes: any VolumeListing
    /// Finds duplicate files (SPEC-006).
    public let duplicateFinder: any DuplicateFinding
    /// The similar-photos finder (SPEC-017); nil in previews.
    public let similarPhotoFinder: (any SimilarPhotoFinding)?
    /// Cloud-storage analysis (SPEC-018); nil in previews.
    public let cloudAnalyzer: (any CloudStorageAnalyzing)?
    /// Evicts one item's local copy via the OS (SPEC-018 REQ-CLD-04); nil in previews.
    public let cloudEvictor: (any CloudEvicting)?
    /// The folders the person chose; only the App Store edition has them (SPEC-023), else nil.
    public let folderGrants: FolderGrantStore?

    public init(
        diskIndex: any DiskIndexing,
        spaceMapBuilder: any SpaceMapBuilding,
        volumes: any VolumeListing,
        duplicateFinder: any DuplicateFinding,
        similarPhotoFinder: (any SimilarPhotoFinding)? = nil,
        cloudAnalyzer: (any CloudStorageAnalyzing)? = nil,
        cloudEvictor: (any CloudEvicting)? = nil,
        folderGrants: FolderGrantStore? = nil
    ) {
        self.diskIndex = diskIndex
        self.spaceMapBuilder = spaceMapBuilder
        self.volumes = volumes
        self.duplicateFinder = duplicateFinder
        self.similarPhotoFinder = similarPhotoFinder
        self.cloudAnalyzer = cloudAnalyzer
        self.cloudEvictor = cloudEvictor
        self.folderGrants = folderGrants
    }
}

/// Installed apps, their leftovers and login items.
public struct ApplicationModules: Sendable {
    /// Installed apps, their leftovers and whether they run (SPEC-007).
    public let appIndex: any AppIndexing
    public let leftoverLocator: any LeftoverLocating
    public let runningApps: any RunningAppControlling
    /// Leftovers of removed apps (REQ-APP-04).
    public let orphanFinder: any OrphanFinding
    /// Login items, read only, and the way to System Settings (REQ-APP-05).
    public let loginItems: any LoginItemListing
    public let loginItemSettings: any LoginItemSettingsOpening

    public init(
        appIndex: any AppIndexing,
        leftoverLocator: any LeftoverLocating,
        runningApps: any RunningAppControlling,
        orphanFinder: any OrphanFinding,
        loginItems: any LoginItemListing,
        loginItemSettings: any LoginItemSettingsOpening
    ) {
        self.appIndex = appIndex
        self.leftoverLocator = leftoverLocator
        self.runningApps = runningApps
        self.orphanFinder = orphanFinder
        self.loginItems = loginItems
        self.loginItemSettings = loginItemSettings
    }
}

/// Health, maintenance, processes and load.
public struct PerformanceModules: Sendable {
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
    /// Network throughput for the menu bar agent (SPEC-010 REQ-MBA-02); nil in previews.
    public let networkActivity: (any NetworkActivitySampling)?

    public init(
        health: any HealthChecking,
        maintenance: any MaintenanceRunning,
        clipboard: any ClipboardWriting,
        processes: any ProcessListing,
        appQuitter: any AppQuitting,
        cpuLoad: any CPULoadReading,
        networkActivity: (any NetworkActivitySampling)? = nil
    ) {
        self.health = health
        self.maintenance = maintenance
        self.clipboard = clipboard
        self.processes = processes
        self.appQuitter = appQuitter
        self.cpuLoad = cpuLoad
        self.networkActivity = networkActivity
    }
}

/// Traces and permissions.
public struct PrivacyModules: Sendable {
    /// Browser data (SPEC-009 REQ-PRV-01).
    public let browserData: any BrowserDataLocating
    /// Read-only permissions audit (SPEC-009 REQ-PRV-04).
    public let permissions: any PermissionAuditing
    /// Clears the recent-items lists (SPEC-009 REQ-PRV-03); nil in previews and tests without it.
    public let recentItems: (any RecentItemsClearing)?

    public init(
        browserData: any BrowserDataLocating,
        permissions: any PermissionAuditing,
        recentItems: (any RecentItemsClearing)? = nil
    ) {
        self.browserData = browserData
        self.permissions = permissions
        self.recentItems = recentItems
    }
}

/// Settings and what applies them.
public struct SettingsModules: Sendable {
    /// Language and dry-run settings.
    public let preferences: any PreferencesStore
    /// Which settings are pinned by the managed config, so Settings can lock them.
    public let managedSettings: any ManagedSettingsReporting
    /// Restarts MacGlanz so a new language applies.
    public let relauncher: any AppRelaunching
    /// Starts the agent at login when enabled (SPEC-010 REQ-MBA-05); nil in previews.
    public let agentLoginItem: (any AgentLoginItemControlling)?
    /// The loaded plugin rule files, listed in Settings → Rules (SPEC-019 REQ-RUL-11).
    public let rulePlugins: [PluginInfo]

    public init(
        preferences: any PreferencesStore,
        managedSettings: any ManagedSettingsReporting,
        relauncher: any AppRelaunching,
        agentLoginItem: (any AgentLoginItemControlling)? = nil,
        rulePlugins: [PluginInfo] = []
    ) {
        self.preferences = preferences
        self.managedSettings = managedSettings
        self.relauncher = relauncher
        self.agentLoginItem = agentLoginItem
        self.rulePlugins = rulePlugins
    }
}

/// The schedule and requests from AI assistants.
public struct AutomationModules: Sendable {
    /// The schedule (SPEC-013): power state and the one quiet notification per run.
    public let power: any PowerStateReading
    public let notifier: any RunNotifying
    /// The local channel on which the MCP server publishes actions waiting for the human (SPEC-016 §5).
    public let approvals: any AgentApprovalBridging
    /// The pre-authorizations for assistants, which count once the person allows them (REQ-MCP-13).
    public let policies: any AgentPolicyReading
    /// What runs now, so the schedule leaves the data of running programs alone (SPEC-013 §7).
    public let activity: any ActivityChecking

    public init(
        power: any PowerStateReading,
        notifier: any RunNotifying,
        approvals: any AgentApprovalBridging,
        policies: any AgentPolicyReading,
        activity: any ActivityChecking
    ) {
        self.activity = activity
        self.policies = policies
        self.power = power
        self.notifier = notifier
        self.approvals = approvals
    }
}

/// The audit log, its report and the disk snapshots.
public struct RecordModules: Sendable {
    /// The audit log (SPEC-014): written by the model for what the Cleaner does not see.
    public let audit: any AuditLogStore
    /// Renders the audit report as PDF (SPEC-014 REQ-AUD-05); nil in previews and tests.
    public let auditRenderer: (any AuditReportRendering)?
    /// The app's version, for the exported audit report (SPEC-014 REQ-AUD-05).
    public let appVersion: String
    /// Disk snapshots after every completed scan (SPEC-015 REQ-HST-01); nil in previews and tests.
    public let snapshotStore: (any SnapshotStore)?
    public let snapshotCapturer: (any SnapshotCapturing)?

    public init(
        audit: any AuditLogStore,
        auditRenderer: (any AuditReportRendering)? = nil,
        appVersion: String = "1.0",
        snapshotStore: (any SnapshotStore)? = nil,
        snapshotCapturer: (any SnapshotCapturing)? = nil
    ) {
        self.audit = audit
        self.auditRenderer = auditRenderer
        self.appVersion = appVersion
        self.snapshotStore = snapshotStore
        self.snapshotCapturer = snapshotCapturer
    }
}
