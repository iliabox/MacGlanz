// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MacGlanzClean
import MacGlanzCore
import MacGlanzRuntime
import MacGlanzScan
import MacGlanzSystem
import MacGlanzUI
import SwiftUI

/// Builds the real object graph once (docs/05 §3: constructor injection, no singletons).
@MainActor
enum CompositionRoot {
    /// The shared engine and what only the app adds to it.
    private struct Infra {
        let engine: Engine
        /// Only the App Store edition has chosen folders (SPEC-023).
        let grants: FolderGrantStore?
        let smartScan: any Scanning
        let rules: RuleSet
    }

    private static func makeInfra() -> Infra {
        // In the sandbox the home is the container, so the real one comes from the account database.
        let home = UserHome.current()
        let grants = BuildFlavor.isMAS ? FolderGrantStore(
            fileURL: URL.applicationSupportDirectory.appending(path: "\(AppConstants.bundleID)/folder-grants.json"),
            resolver: SecurityScopedBookmarks()
        ) : nil
        let chosenRoots: (@Sendable () -> [URL])? = grants.map { store in { @Sendable in store.readyFolders } }
        // Rules are loaded once, logged once, and shared by the catalog and the Settings → Rules list.
        let engine = Engine(environment: RuntimeEnvironment(
            homeDirectory: home, chosenRoots: chosenRoots, ruleLoading: .once, auditRetention: FileAuditLog.retention
        ))
        return Infra(engine: engine, grants: grants, smartScan: smartScan(engine), rules: engine.smartScanRules())
    }

    /// Kept for the app's lifetime: without an owner the agent's channel closes at once.
    private static var agentLink: AgentLink?

    static func makeModel() -> AppModel {
        let infra = makeInfra()
        let model = AppModel(services: makeServices(infra))
        model.workFeed = infra.engine.workFeed
        // The App Store build has no agent.
        if !BuildFlavor.isMAS { agentLink = AgentLink(model: model) }
        model.settings.applyManagedAgentSetting()
        return model
    }

    /// What the app delegate asks about the menu bar item, so a pin counts there too.
    private(set) static var menuBarPreferences: any MenuBarPreferences = DefaultsPreferencesStore()

    /// The real `AppServices` for the app's model, built from the shared infrastructure.
    private static func makeServices(_ infra: Infra) -> AppServices {
        let engine = infra.engine
        let own = DefaultsPreferencesStore(defaults: engine.preferenceDefaults)
        let preferences = ManagedPreferencesStore(base: own, managed: engine.managed)
        menuBarPreferences = preferences
        // Before the model exists: macOS settles the language at the first localized string.
        own.applyDefaultLanguage()
        preferences.applyManagedLanguage()
        return AppServices(
            cleaning: cleaning(infra, engine: engine),
            storage: storage(infra, engine: engine),
            applications: applications(engine: engine),
            performance: performance(),
            privacy: privacy(engine: engine),
            settings: settings(engine: engine, preferences: preferences),
            automation: automation(engine: engine),
            records: records(engine: engine),
            homeDirectory: engine.homeDirectory,
            filePresenter: FinderFilePresenter()
        )
    }

    private static func cleaning(_ infra: Infra, engine: Engine) -> CleaningModules {
        let fileSystem = engine.fileSystem
        let store = engine.store
        let home = engine.homeDirectory
        let index = engine.diskIndex
        let ignore = engine.ignore
        return CleaningModules(
            smartScanner: infra.smartScan,
            cleaner: engine.cleaner,
            junkRules: infra.rules,
            history: engine.history,
            restrictions: engine.restrictions,
            ignoreStore: ignore,
            shredder: Shredder(store: store, homeDirectory: home),
            trashInspector: UserTrashInspector(fileSystem: fileSystem, index: index, homeDirectory: home),
            trashOpener: FinderTrashOpener()
        )
    }

    private static func storage(_ infra: Infra, engine: Engine) -> StorageModules {
        let fileSystem = engine.fileSystem
        let home = engine.homeDirectory
        let index = engine.diskIndex
        let ignore = engine.ignore
        return StorageModules(
            diskIndex: index,
            spaceMapBuilder: SpaceMapBuilder(fileSystem: fileSystem, ignore: ignore, homeDirectory: home),
            volumes: MountedVolumes(),
            duplicateFinder: engine.duplicateFinder,
            // SPEC-017: read-only similar-photos finder over ~/Pictures, without the Photos library.
            similarPhotoFinder: SimilarPhotoFinder(
                fileSystem: fileSystem, pixels: ImageIOPixelReader(), flags: URLResourceFileFlags(),
                ignore: ignore, homeDirectory: home
            ),
            // SPEC-018: read-only cloud-storage analysis + OS eviction per selected item.
            cloudAnalyzer: CloudStorageAnalyzer(
                fileSystem: fileSystem, flags: URLResourceFileFlags(),
                chosenRoots: { [grants = infra.grants] in grants?.readyFolders ?? [] }
            ),
            cloudEvictor: BrctlEvictor(),
            folderGrants: infra.grants
        )
    }

    private static func applications(engine: Engine) -> ApplicationModules {
        let fileSystem = engine.fileSystem
        let home = engine.homeDirectory
        let index = engine.diskIndex
        return ApplicationModules(
            appIndex: engine.appIndex,
            leftoverLocator: engine.leftoverLocator,
            runningApps: WorkspaceRunningApps(),
            orphanFinder: orphanFinder(fileSystem: fileSystem, index: index, home: home),
            loginItems: loginItems(fileSystem: fileSystem, home: home),
            loginItemSettings: LoginItemSettingsOpener()
        )
    }

    private static func performance() -> PerformanceModules {
        PerformanceModules(
            health: HealthChecker(readings: SystemReadings()),
            maintenance: Maintenance(runner: FoundationProcessRunner(), space: SystemReadings()),
            clipboard: Pasteboard(),
            processes: ProcessMonitor(
                sampler: ProcSampler(), apps: WorkspaceRegularApps(), clock: { DispatchTime.now().uptimeNanoseconds }
            ),
            appQuitter: WorkspaceRegularApps(),
            cpuLoad: CPULoad(sampler: HostCPUTicks()),
            // SPEC-010 REQ-MBA-02/05: network throughput for the agent, and its start at login.
            networkActivity: NetworkThroughput(reading: SystemNetworkBytes(), clock: SystemClock())
        )
    }

    private static func privacy(engine: Engine) -> PrivacyModules {
        let fileSystem = engine.fileSystem
        let home = engine.homeDirectory
        let index = engine.diskIndex
        return PrivacyModules(
            browserData: browserData(fileSystem: fileSystem, index: index, home: home),
            permissions: PermissionAuditor.standard(names: WorkspaceRunningApps()),
            recentItems: RecentItemsClearer()
        )
    }

    private static func settings(engine: Engine, preferences: ManagedPreferencesStore) -> SettingsModules {
        SettingsModules(
            preferences: preferences,
            managedSettings: preferences,
            relauncher: ProcessRelauncher(),
            agentLoginItem: BuildFlavor.isMAS ? nil : SMAppServiceRegistrar(),
            // SPEC-019: the loaded plugin rule files, listed in Settings → Rules.
            rulePlugins: engine.loadedRules?.plugins ?? []
        )
    }

    private static func automation(engine: Engine) -> AutomationModules {
        AutomationModules(
            power: SystemPowerState(),
            notifier: QuietNotifier(),
            approvals: engine.approvals,
            policies: engine.policies,
            activity: SystemActivity()
        )
    }

    private static func records(engine: Engine) -> RecordModules {
        let fileSystem = engine.fileSystem
        let store = engine.store
        let ignore = engine.ignore
        let audit = engine.audit
        return RecordModules(
            audit: audit,
            auditRenderer: PDFKitAuditReportRenderer(),
            appVersion: AppMetadata.ofRunningApp().version,
            snapshotStore: FileSnapshotStore(folderURL: FileSnapshotStore.defaultLocation(), store: store),
            snapshotCapturer: DiskSnapshotBuilder(fileSystem: fileSystem, ignore: ignore)
        )
    }

    /// The smart-scan engine; a broken bundled rules copy must fail loudly (REQ-RUL-04).
    private static func smartScan(_ engine: Engine) -> any Scanning {
        do {
            _ = try ScanModuleCatalog.bundledSmartScanRules(fileSystem: engine.fileSystem, homeDirectory: engine.homeDirectory)
            return try engine.catalog.scanner(for: ScanModuleCatalog.smartScan, root: nil) ?? ScanEngine(scanners: [], workerLimit: 1)
        } catch {
            fatalError("MacGlanz could not load its bundled rules: \(error)")
        }
    }

    /// Leftovers of removed apps (SPEC-007 REQ-APP-04).
    private static func orphanFinder(fileSystem: FileManagerFileSystem, index: any DiskIndexing, home: URL) -> OrphanFinder {
        OrphanFinder(
            fileSystem: fileSystem, diskIndex: index, installed: WorkspaceRunningApps(),
            homeDirectory: home
        )
    }

    /// Installed browsers' cache, history and cookies (SPEC-009 REQ-PRV-01).
    private static func browserData(fileSystem: FileManagerFileSystem, index: any DiskIndexing, home: URL) -> BrowserDataLocator {
        BrowserDataLocator(
            fileSystem: fileSystem, diskIndex: index, installed: WorkspaceRunningApps(), homeDirectory: home
        )
    }

    /// The launch agents of this user and of all users (SPEC-007, read only).
    private static func loginItems(fileSystem: FileManagerFileSystem, home: URL) -> LaunchAgentList {
        LaunchAgentList(folders: [
            LaunchAgentFolder(url: home.appending(component: "Library/LaunchAgents", directoryHint: .isDirectory), scope: .currentUser),
            LaunchAgentFolder(url: URL(filePath: "/Library/LaunchAgents", directoryHint: .isDirectory), scope: .allUsers)
        ], fileSystem: fileSystem)
    }
}

/// Shows the user's Trash in Finder (SPEC-004 REQ-JNK-05). Emptying it is left to macOS.
struct FinderTrashOpener: TrashOpening {
    @MainActor
    func openTrash() {
        guard let trash = FileManager.default.urls(for: .trashDirectory, in: .userDomainMask).first else { return }
        NSWorkspace.shared.open(trash)
    }
}
