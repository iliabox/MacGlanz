// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import MacGlanzScan
import MacGlanzSystem

/// The one graph behind the app, `macglanz-cli` and `macglanz-mcp` (SPEC-024 REQ-SOL-01): what
/// scans, what cleans and what they obey is wired here and nowhere else.
public struct Engine: Sendable {
    public enum RuleLoading: Sendable {
        /// Read at start and kept, as the app does.
        case once
        /// Read again for every scan, so a long-running server sees new plugin rules.
        case perRequest
    }

    public let fileSystem: FileManagerFileSystem
    /// What `fileSystem` reads now.
    public let workFeed = WorkFeed()
    public let store: FileManagerFileStore
    public let homeDirectory: URL
    public let managedReader: LayeredManagedConfigReader
    public let managed: ManagedConfig?
    /// What `defaults write` set as starting values for the person's own settings.
    public let preferenceDefaults: PreferenceDefaults
    /// Why the managed config was rejected, when it was.
    public let managedWarning: String?
    public let restrictions: CleanRestrictions
    public let ignore: UnionIgnoreListStore
    public let history: FileHistoryStore
    public let audit: FileAuditLog
    public let diskIndex: DiskIndex
    public let cleaner: Cleaner
    public let catalog: ScanModuleCatalog
    /// The rules read at start; nil when they are read per request.
    public let loadedRules: PluginLoadResult?
    public let policies: FileAgentPolicyStore
    public let approvals: FileAgentApprovalBridge
    public let duplicateFinder: DuplicateFinder
    public let appIndex: AppIndex
    public let leftoverLocator: LeftoverLocator

    public init(environment: RuntimeEnvironment) {
        let fileSystem = FileManagerFileSystem(feed: workFeed)
        let store = FileManagerFileStore()
        let home = environment.homeDirectory
        // The same file names as each store's default, in the chosen folder.
        let file = { (name: URL) in
            environment.supportDirectory.appending(component: name.lastPathComponent, directoryHint: .inferFromPath)
        }
        let index = DiskIndex(fileSystem: fileSystem)
        DiskIndex.removeObsoleteCache(store: store, at: file(DiskIndex.obsoleteCacheLocation()))
        // SPEC-020: the managed config is never written by MacGlanz; its ignorePaths are read-only
        // additions to the ignore list.
        let managedReader = LayeredManagedConfigReader(
            file: FileManagedConfigReader(fileURL: environment.managedConfigFile, store: store),
            preferences: environment.managedPreferences
        )
        let managed = managedReader.managedConfig()
        let ignore = FileIgnoreListStore.withManagedPaths(
            managed, fileURL: file(FileIgnoreListStore.defaultLocation()), store: store, homeDirectory: home
        )
        let audit = FileAuditLog(fileURL: file(FileAuditLog.defaultLocation()), store: store)
        if let retention = environment.auditRetention {
            audit.removeEvents(olderThan: retention, now: SystemClock().now())
        }
        let history = FileHistoryStore(fileURL: file(FileHistoryStore.defaultLocation()), store: store)
        let restrictions = CleanRestrictions(managed: managed)
        let openFiles = LsofOpenFileChecker(runner: FoundationProcessRunner())
        let loaded: PluginLoadResult? = switch environment.ruleLoading {
        case .once: AppRules.loadAll(fileSystem: fileSystem, homeDirectory: home, audit: audit)
        case .perRequest: nil
        }
        let loadRules: (@Sendable (URL) throws -> RuleSet)? = loaded.map { result in
            { @Sendable _ in result.ruleSet.smartScanRules() }
        }

        self.fileSystem = fileSystem
        self.store = store
        self.homeDirectory = home
        self.managedReader = managedReader
        self.managed = managed
        self.preferenceDefaults = managedReader.preferenceDefaults
        self.managedWarning = managedReader.lastWarning
        self.restrictions = restrictions
        self.ignore = ignore
        self.history = history
        self.audit = audit
        self.diskIndex = index
        self.loadedRules = loaded
        cleaner = Cleaner(
            trash: FileManagerTrashService(store: store, homeDirectory: home), history: history, fileSystem: fileSystem,
            ignore: ignore, homeDirectory: home, audit: audit, restrictions: restrictions, openFiles: openFiles
        )
        catalog = ScanModuleCatalog(
            fileSystem: fileSystem, ignore: ignore, homeDirectory: home,
            workerLimit: ScanEngine.defaultWorkerLimit(cores: ProcessInfo.processInfo.activeProcessorCount),
            loadRules: loadRules, diskIndex: index, audit: audit, openFiles: openFiles,
            chosenRoots: environment.chosenRoots
        )
        policies = FileAgentPolicyStore(fileURL: file(FileAgentPolicyStore.defaultLocation()), store: store)
        let bridge = FileAgentApprovalBridge.defaultLocations()
        approvals = FileAgentApprovalBridge(pendingURL: file(bridge.pending), decisionsURL: file(bridge.decisions), store: store)
        let finders = Finders(fileSystem: fileSystem, index: index, ignore: ignore, home: home)
        duplicateFinder = finders.duplicates
        appIndex = finders.apps
        leftoverLocator = finders.leftovers
    }

    /// Duplicates (SPEC-006: the home folder without ~/Library), installed apps and their leftovers.
    private struct Finders {
        let duplicates: DuplicateFinder
        let apps: AppIndex
        let leftovers: LeftoverLocator

        init(fileSystem: FileManagerFileSystem, index: DiskIndex, ignore: any IgnoreListProviding, home: URL) {
            duplicates = DuplicateFinder(
                fileSystem: fileSystem, hasher: SHA256Hasher(fileSystem: fileSystem), roots: [home],
                excluding: [home.appending(component: "Library", directoryHint: .isDirectory)],
                ignore: ignore, homeDirectory: home, minSize: DuplicateFinder.appMinimumSize
            )
            apps = AppIndex(
                fileSystem: fileSystem,
                metadata: BundleMetadataReader(fileSystem: fileSystem, lastUsed: SpotlightLastUsed()),
                diskIndex: index,
                roots: [URL(filePath: "/Applications", directoryHint: .isDirectory),
                        home.appending(component: "Applications", directoryHint: .isDirectory)]
            )
            leftovers = LeftoverLocator(fileSystem: fileSystem, diskIndex: index, homeDirectory: home)
        }
    }

    /// The junk rules an agent policy or the app judges by: the same ones the scans use (SPEC-019).
    public func smartScanRules() -> RuleSet {
        let result = loadedRules ?? AppRules.loadAll(fileSystem: fileSystem, homeDirectory: homeDirectory)
        return result.ruleSet.smartScanRules()
    }
}
