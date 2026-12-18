// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MacGlanzClean
import MacGlanzCore
import MacGlanzScan
import MacGlanzSystem
import MacGlanzUI
import SwiftUI

/// Composition root (docs/05 §3): the only place that builds the object graph.
@main
struct MacGlanzApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = CompositionRoot.makeModel()

    var body: some Scene {
        WindowGroup("MacGlanz", id: "main") {
            RootView()
                .environment(model)
                .task { model.startAgentApprovalWatcher() }
        }
        .defaultSize(width: 980, height: 640)
        .windowResizability(.contentMinSize)
        .commands {
            MacGlanzCommands(model: model)
        }

        Settings {
            SettingsView()
                .environment(model)
        }

        // SPEC-010, owner decision 4A: part of MacGlanz, shown only when turned on in Settings.
        MenuBarExtra(
            isInserted: Binding(get: { model.showsMenuBarItem }, set: { model.setShowsMenuBarItem($0) })
        ) {
            MenuBarContent(showMainWindow: { MenuBarActions.showMainWindow() }, quitApp: { NSApp.terminate(nil) })
                .environment(model)
        } label: {
            if let icon = AppIcon.menuBarImage() {
                Image(nsImage: icon)
                    .accessibilityLabel("MacGlanz")
            } else {
                Image(systemName: "sparkles")
                    .accessibilityLabel("MacGlanz")
            }
        }
        .menuBarExtraStyle(.window)
    }
}

/// What the menu bar item needs from AppKit.
@MainActor
enum MenuBarActions {
    /// Brings MacGlanz's window to the front; false when there is none, so a new one is opened.
    static func showMainWindow() -> Bool {
        NSApp.activate()
        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") ?? false }) else {
            return false
        }
        window.makeKeyAndOrderFront(nil)
        return true
    }
}

/// Makes `swift run` behave like a bundled app: Dock icon, menu bar, focused window.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private nonisolated(unsafe) var appearanceObservation: NSKeyValueObservation?
    private var aboutWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        if Bundle.main.bundleIdentifier == nil {
            // Bare `swift run` binary has no bundle icon: set the Dock icon ourselves and follow
            // the system appearance. A bundled .app gets its icon from CFBundleIconFile
            // (AppIcon.icns), which the system also restyles for the Dark/Tinted icon styles.
            Self.updateDockIcon()
            appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.new, .initial]) { _, _ in
                Task { @MainActor in AppDelegate.updateDockIcon() }
            }
        }
        NSApp.activate()
        removeFileAndEditMenus()
        retargetAboutItem()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        // KVO on effectiveAppearance does not always fire for the Dock icon; re-assert on activation.
        if Bundle.main.bundleIdentifier == nil {
            Self.updateDockIcon()
        }
    }

    deinit {
        appearanceObservation?.invalidate()
    }

    /// Sets the Dock icon to the variant matching the current system appearance.
    @MainActor private static func updateDockIcon() {
        if let icon = AppIcon.image() {
            NSApp.applicationIconImage = icon
        }
    }

    /// With the menu bar item on, MacGlanz keeps running there when its window closes.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !DefaultsPreferencesStore().showsMenuBarItem
    }

    /// Owner decision: no documents and no text editing, so the system File and Edit menus go away.
    /// Menus are matched by their items' standard actions, so this works in any system language.
    private func removeFileAndEditMenus() {
        guard let mainMenu = NSApp.mainMenu else { return }
        let editActions: Set<Selector> = Set([
            "undo:", "redo:", "cut:", "copy:", "paste:", "delete:", "selectAll:"
        ].map { Selector($0) })
        let fileActions: Set<Selector> = Set([
            "performClose:", "newWindow:", "openDocument:"
        ].map { Selector($0) })
        for (index, item) in mainMenu.items.enumerated().reversed() {
            let actions = Set(item.submenu?.items.compactMap(\.action) ?? [])
            if !actions.isDisjoint(with: editActions) || !actions.isDisjoint(with: fileActions) {
                mainMenu.removeItem(at: index)
            }
        }
    }

    /// The app menu is the one containing Quit; found by its standard action, so this works
    /// in any system language. The stock About panel is replaced with our own (icon, version,
    /// author), and our Help item goes right after it — the standard place for a small app,
    /// no custom Help menu needed.
    private func retargetAboutItem() {
        guard let appMenu = NSApp.mainMenu?.items
            .first(where: { $0.submenu?.items.contains(where: { $0.action == #selector(NSApplication.terminate(_:)) }) ?? false })?
            .submenu,
            let aboutItem = appMenu.items.first(where: { $0.action == #selector(NSApplication.orderFrontStandardAboutPanel(_:)) })
        else { return }
        aboutItem.target = self
        aboutItem.action = #selector(showAboutPanel)
    }

    /// Help is the standard macOS mechanism: the bundled help book (macos/Help/MacGlanz.help),
    /// wired via CFBundleHelpBookFolder in the app bundle's Info.plist, opened by the system
    /// Help menu.

    @objc private func showAboutPanel() {
        NSApp.activate()
        if let aboutWindow {
            aboutWindow.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: AboutView()))
        window.styleMask = [.titled, .closable]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        aboutWindow = window
    }
}

/// Builds the real object graph once (docs/05 §3: constructor injection, no singletons).
@MainActor
enum CompositionRoot {
    /// The shared infrastructure the services are built from.
    private struct Infra {
        let fileSystem: FileManagerFileSystem
        let store: FileManagerFileStore
        let home: URL
        /// Only the App Store edition has chosen folders (SPEC-023).
        let grants: FolderGrantStore?
        let index: DiskIndex
        let ignore: UnionIgnoreListStore
        let managed: ManagedConfig?
        let rules: RuleSet
        let rulePlugins: [PluginInfo]
        let smartScan: any Scanning
        let history: FileHistoryStore
        let snapshots: FileSnapshotStore
        let audit: FileAuditLog
        let cleaner: Cleaner
    }

    private static func makeInfra() -> Infra {
        let fileSystem = FileManagerFileSystem()
        let store = FileManagerFileStore()
        // In the sandbox the home is the container, so the real one comes from the account database.
        let home = UserHome.current()
        let grants = BuildFlavor.isMAS ? FolderGrantStore(
            fileURL: URL.applicationSupportDirectory.appending(path: "\(AppConstants.bundleID)/folder-grants.json"),
            resolver: SecurityScopedBookmarks()
        ) : nil
        let chosenRoots: (@Sendable () -> [URL])? = grants.map { store in { @Sendable in store.readyFolders } }
        let index = DiskIndex(fileSystem: fileSystem)
        DiskIndex.removeObsoleteCache(store: store)
        // SPEC-020: managed config (never written by the app) overlays user defaults; its
        // ignorePaths are read-only additions to the ignore list.
        let managedReader = FileManagedConfigReader(store: store)
        let managed = managedReader.managedConfig()
        let ignore = FileIgnoreListStore.withManagedPaths(managed, store: store, homeDirectory: home)
        let audit = FileAuditLog(fileURL: FileAuditLog.defaultLocation(), store: store)
        audit.removeEvents(olderThan: FileAuditLog.retention, now: SystemClock().now())
        // Bundled rules merged with the plugin rules.d directories (SPEC-019); loaded once,
        // logged once, shared by the catalog and the Settings → Rules list.
        let ruleLoad = AppRules.loadAll(fileSystem: fileSystem, homeDirectory: home, audit: audit)
        let catalog = ScanModuleCatalog(
            fileSystem: fileSystem, ignore: ignore, homeDirectory: home,
            workerLimit: ScanEngine.defaultWorkerLimit(cores: ProcessInfo.processInfo.activeProcessorCount),
            loadRules: { _ in ruleLoad.ruleSet.smartScanRules() },
            diskIndex: index,
            openFiles: LsofOpenFileChecker(runner: FoundationProcessRunner()),
            chosenRoots: chosenRoots
        )
        let (rules, smartScan) = smartScan(fileSystem: fileSystem, catalog: catalog, home: home, ruleSet: ruleLoad.ruleSet)
        let history = FileHistoryStore(fileURL: FileHistoryStore.defaultLocation(), store: store)
        let snapshots = FileSnapshotStore(folderURL: FileSnapshotStore.defaultLocation(), store: store)
        let cleaner = Cleaner(
            trash: FileManagerTrashService(store: store, homeDirectory: home), history: history,
            fileSystem: fileSystem, ignore: ignore, homeDirectory: home, audit: audit,
            restrictions: CleanRestrictions(managed: managed),
            openFiles: LsofOpenFileChecker(runner: FoundationProcessRunner())
        )
        return Infra(
            fileSystem: fileSystem, store: store, home: home, grants: grants, index: index, ignore: ignore, managed: managed,
            rules: rules, rulePlugins: ruleLoad.plugins, smartScan: smartScan, history: history, snapshots: snapshots,
            audit: audit, cleaner: cleaner
        )
    }

    /// Kept for the app's lifetime: without an owner the agent's channel closes at once.
    private static var agentLink: AgentLink?

    static func makeModel() -> AppModel {
        let infra = makeInfra()
        let model = AppModel(services: makeServices(infra))
        // The App Store build has no agent.
        if !BuildFlavor.isMAS { agentLink = AgentLink(model: model) }
        model.applyManagedAgentSetting()
        return model
    }

    /// The real `AppServices` for the app's model, built from the shared infrastructure.
    private static func makeServices(_ infra: Infra) -> AppServices {
        let fileSystem = infra.fileSystem
        let store = infra.store
        let home = infra.home
        let index = infra.index
        let ignore = infra.ignore
        let history = infra.history
        let snapshots = infra.snapshots
        let audit = infra.audit
        return AppServices(
            smartScanner: infra.smartScan, cleaner: infra.cleaner, junkRules: infra.rules, history: history,
            trashInspector: UserTrashInspector(fileSystem: fileSystem, index: index, homeDirectory: home),
            trashOpener: FinderTrashOpener(),
            homeDirectory: home,
            filePresenter: FinderFilePresenter(),
            ignoreStore: ignore,
            preferences: ManagedPreferencesStore(base: DefaultsPreferencesStore(), managed: infra.managed),
            relauncher: ProcessRelauncher(),
            spaceMapBuilder: SpaceMapBuilder(fileSystem: fileSystem, ignore: ignore, homeDirectory: home),
            volumes: MountedVolumes(),
            duplicateFinder: Self.makeDuplicateFinder(fileSystem: fileSystem, ignore: ignore, home: home),
            appIndex: appIndex(fileSystem: fileSystem, index: index, home: home),
            leftoverLocator: LeftoverLocator(fileSystem: fileSystem, diskIndex: index, homeDirectory: home),
            runningApps: WorkspaceRunningApps(),
            orphanFinder: orphanFinder(fileSystem: fileSystem, index: index, home: home),
            loginItems: loginItems(fileSystem: fileSystem, home: home),
            loginItemSettings: LoginItemSettingsOpener(),
            health: HealthChecker(readings: SystemReadings()),
            maintenance: Maintenance(runner: FoundationProcessRunner(), space: SystemReadings()),
            clipboard: Pasteboard(),
            processes: ProcessMonitor(
                sampler: ProcSampler(), apps: WorkspaceRegularApps(), clock: { DispatchTime.now().uptimeNanoseconds }
            ),
            appQuitter: WorkspaceRegularApps(),
            cpuLoad: CPULoad(sampler: HostCPUTicks()),
            browserData: browserData(fileSystem: fileSystem, index: index, home: home),
            permissions: PermissionAuditor.standard(names: WorkspaceRunningApps()),
            shredder: Shredder(store: store, homeDirectory: home),
            audit: audit,
            power: SystemPowerState(), notifier: QuietNotifier(),
            diskIndex: index,
            approvals: FileAgentApprovalBridge.default(store: store),
            recentItems: RecentItemsClearer(),
            restrictions: CleanRestrictions(managed: infra.managed),
            snapshotStore: snapshots,
            snapshotCapturer: DiskSnapshotBuilder(fileSystem: fileSystem, ignore: ignore),
            appVersion: AppMetadata.ofRunningApp().version,
            auditRenderer: PDFKitAuditReportRenderer(),
            // SPEC-010 REQ-MBA-02/05: network throughput for the agent, and its start at login.
            networkActivity: NetworkThroughput(reading: SystemNetworkBytes(), clock: SystemClock()),
            agentLoginItem: BuildFlavor.isMAS ? nil : SMAppServiceRegistrar(),
            // SPEC-019: the loaded plugin rule files, listed in Settings → Rules.
            rulePlugins: infra.rulePlugins,
            // SPEC-018: read-only cloud-storage analysis + OS eviction per selected item.
            cloudAnalyzer: CloudStorageAnalyzer(fileSystem: fileSystem, flags: URLResourceFileFlags()),
            cloudEvictor: BrctlEvictor(),
            // SPEC-017: read-only similar-photos finder over ~/Pictures, without the Photos library.
            similarPhotoFinder: SimilarPhotoFinder(
                fileSystem: fileSystem, pixels: ImageIOPixelReader(), flags: URLResourceFileFlags(),
                ignore: ignore, homeDirectory: home
            ),
            folderGrants: infra.grants
        )
    }

    /// The duplicate finder over the home folder, excluding ~/Library (SPEC-006).
    private static func makeDuplicateFinder(
        fileSystem: FileManagerFileSystem, ignore: any IgnoreListProviding, home: URL
    ) -> DuplicateFinder {
        DuplicateFinder(
            fileSystem: fileSystem, hasher: SHA256Hasher(fileSystem: fileSystem), roots: [home],
            excluding: [home.appending(component: "Library", directoryHint: .isDirectory)],
            ignore: ignore, homeDirectory: home, minSize: DuplicateFinder.appMinimumSize
        )
    }

    /// The merged rules (bundled + plugins) and the smart-scan engine; a broken bundled rules
    /// copy must fail loudly (REQ-RUL-04).
    private static func smartScan(
        fileSystem: FileManagerFileSystem, catalog: ScanModuleCatalog, home: URL, ruleSet: RuleSet
    ) -> (rules: RuleSet, scanner: any Scanning) {
        do {
            _ = try ScanModuleCatalog.bundledSmartScanRules(fileSystem: fileSystem, homeDirectory: home)
            let scanner = try catalog.scanner(for: ScanModuleCatalog.smartScan, root: nil) ?? ScanEngine(scanners: [], workerLimit: 1)
            return (ruleSet.smartScanRules(), scanner)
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

    /// Apps in /Applications and ~/Applications (SPEC-007 REQ-APP-01).
    private static func appIndex(fileSystem: FileManagerFileSystem, index: any DiskIndexing, home: URL) -> AppIndex {
        AppIndex(
            fileSystem: fileSystem,
            metadata: BundleMetadataReader(fileSystem: fileSystem, lastUsed: SpotlightLastUsed()),
            diskIndex: index,
            roots: [URL(filePath: "/Applications", directoryHint: .isDirectory),
                    home.appending(component: "Applications", directoryHint: .isDirectory)]
        )
    }

    private static func systemVersion() -> String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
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
