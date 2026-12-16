// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// Bundle details from a table of bundle path → metadata; any other bundle has none.
public struct StubBundleMetadata: BundleMetadataReading {
    private let table: [String: BundleMetadata]

    public init(_ table: [String: BundleMetadata]) {
        self.table = table
    }

    public func metadata(ofBundleAt url: URL) -> BundleMetadata? {
        table[PathMath.path(of: url)]
    }
}

/// A fixed list of installed apps; counts how often it was read.
public final class StubAppIndex: AppIndexing {
    private let apps: [AppInfo]
    private let count = Mutex(0)

    public init(_ apps: [AppInfo]) {
        self.apps = apps
    }

    public var calls: Int { count.withLock { $0 } }

    public func allApps() -> [AppInfo] {
        count.withLock { $0 += 1 }
        return apps
    }
}

/// Leftovers from a table of app id → leftovers.
public struct StubLeftoverLocator: LeftoverLocating {
    private let table: [String: [Leftover]]

    public init(_ table: [String: [Leftover]]) {
        self.table = table
    }

    public func leftovers(for app: AppInfo) -> [Leftover] {
        table[app.id] ?? []
    }
}

/// Running apps from a set of bundle ids; records quit requests instead of quitting anything.
public final class SpyRunningApps: RunningAppControlling {
    private struct State {
        var running: Set<String>
        var quits: [String] = []
    }

    private let state: Mutex<State>

    public init(running: Set<String> = []) {
        state = Mutex(State(running: running))
    }

    public var quitRequests: [String] { state.withLock { $0.quits } }

    public func setRunning(_ running: Set<String>) {
        state.withLock { $0.running = running }
    }

    public func isRunning(bundleID: String) -> Bool {
        state.withLock { $0.running.contains(bundleID) }
    }

    public func quit(bundleID: String) {
        state.withLock { $0.quits.append(bundleID) }
    }
}

/// Installed bundle ids from a set, case ignored.
public struct StubInstalledApps: InstalledAppChecking {
    private let ids: Set<String>

    public init(_ ids: Set<String>) {
        self.ids = Set(ids.map { $0.lowercased() })
    }

    public func isInstalled(bundleID: String) -> Bool {
        ids.contains(bundleID.lowercased())
    }
}

/// A fixed list of orphaned leftovers; counts the searches.
public final class StubOrphanFinder: OrphanFinding {
    private let result: [Orphan]
    private let count = Mutex(0)

    public init(_ result: [Orphan]) {
        self.result = result
    }

    public var calls: Int { count.withLock { $0 } }

    public func orphans() -> [Orphan] {
        count.withLock { $0 += 1 }
        return result
    }
}

/// A fixed list of login items.
public struct StubLoginItems: LoginItemListing {
    private let items: [LoginItem]

    public init(_ items: [LoginItem] = []) {
        self.items = items
    }

    public func loginItems() -> [LoginItem] { items }
}

/// Counts requests to open System Settings instead of opening it.
public final class SpyLoginItemSettings: LoginItemSettingsOpening {
    private let count = Mutex(0)

    public init() {}

    public var opened: Int { count.withLock { $0 } }

    public func openLoginItemSettings() {
        count.withLock { $0 += 1 }
    }
}

/// A fixed health reading; counts the reads.
public final class StubHealth: HealthChecking {
    private let result: HealthStatus
    private let count = Mutex(0)

    public init(_ result: HealthStatus) {
        self.result = result
    }

    public var calls: Int { count.withLock { $0 } }

    public func status() -> HealthStatus {
        count.withLock { $0 += 1 }
        return result
    }
}

/// Fixed maintenance outcomes; records which tasks ran and never runs a command.
public final class StubMaintenance: MaintenanceRunning {
    private let outcomes: [MaintenanceTaskID: Result<MaintenanceOutcome, MaintenanceError>]
    private let calls = Mutex<[MaintenanceTaskID]>([])

    public init(_ outcomes: [MaintenanceTaskID: Result<MaintenanceOutcome, MaintenanceError>] = [:]) {
        self.outcomes = outcomes
    }

    public var ran: [MaintenanceTaskID] { calls.withLock { $0 } }

    public func run(_ task: MaintenanceTaskID) async throws -> MaintenanceOutcome {
        calls.withLock { $0.append(task) }
        guard let outcome = outcomes[task] else { throw MaintenanceError.needsAdministrator }
        return try outcome.get()
    }
}

/// Records copied text instead of touching the clipboard.
public final class SpyClipboard: ClipboardWriting {
    private let texts = Mutex<[String]>([])

    public init() {}

    public var copied: [String] { texts.withLock { $0 } }

    public func copy(_ text: String) {
        texts.withLock { $0.append(text) }
    }
}

/// A fixed process list.
public struct StubProcesses: ProcessListing {
    private let processes: [RunningProcess]

    public init(_ processes: [RunningProcess] = []) {
        self.processes = processes
    }

    public func snapshot() -> [RunningProcess] { processes }
}

/// Records quit requests instead of quitting anything.
public final class SpyAppQuitter: AppQuitting {
    private let pids = Mutex<[Int32]>([])

    public init() {}

    public var quitPIDs: [Int32] { pids.withLock { $0 } }

    public func quit(processID: Int32) {
        pids.withLock { $0.append(processID) }
    }
}

/// A fixed processor load.
public struct StubCPULoad: CPULoadReading {
    private let percent: Double?

    public init(_ percent: Double? = nil) {
        self.percent = percent
    }

    public func cpuPercent() -> Double? { percent }
}

/// A fixed update check result that records which apps it was asked about; no network.
public final class StubUpdateChecker: UpdateChecking {
    private let result: UpdateCheckResult
    private let paths = Mutex<[URL]>([])

    public init(_ result: UpdateCheckResult = UpdateCheckResult(checked: 0, failed: 0, updates: [])) {
        self.result = result
    }

    public var checkedPaths: [URL] { paths.withLock { $0 } }

    public func check(appsAt paths: [URL]) async -> UpdateCheckResult {
        self.paths.withLock { $0 += paths }
        return result
    }
}

/// Records apps it was asked to open instead of opening them.
public final class SpyAppOpener: AppOpening {
    private let urls = Mutex<[URL]>([])

    public init() {}

    public var opened: [URL] { urls.withLock { $0 } }

    public func openApp(at url: URL) {
        urls.withLock { $0.append(url) }
    }
}

/// A fixed list of browser data.
public struct StubBrowserData: BrowserDataLocating {
    private let data: [BrowserData]

    public init(_ data: [BrowserData] = []) {
        self.data = data
    }

    public func browserData() -> [BrowserData] { data }
}

/// A fixed permissions audit.
public struct StubPermissions: PermissionAuditing {
    private let result: PermissionAudit

    public init(_ result: PermissionAudit = PermissionAudit(grants: [], isComplete: true)) {
        self.result = result
    }

    public func audit() -> PermissionAudit { result }
}

/// A fixed power state.
public struct StubPowerState: PowerStateReading {
    public let shouldSaveEnergy: Bool

    public init(onBattery: Bool = false) {
        shouldSaveEnergy = onBattery
    }
}

/// Records notifications instead of showing them.
public final class SpyNotifier: RunNotifying {
    private let messages = Mutex<[String]>([])

    public init() {}

    public var sent: [String] { messages.withLock { $0 } }

    public func notify(title: String, body: String) {
        messages.withLock { $0.append(title + " " + body) }
    }
}
