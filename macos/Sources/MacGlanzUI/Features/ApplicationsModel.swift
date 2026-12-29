// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Observation
import SwiftUI

/// Installed apps and uninstalling one with its leftovers (SPEC-007).
@MainActor
@Observable
public final class ApplicationsModel: ItemListingFeature {
    struct Dependencies {
        let appIndex: any AppIndexing
        let leftoverLocator: any LeftoverLocating
        let runningApps: any RunningAppControlling
        let clock: any Clock
    }

    public internal(set) var apps: [InstalledApp]
    public var selectedAppID: InstalledApp.ID? {
        // Leftovers belong to one app: another selection must never uninstall with them.
        didSet {
            guard selectedAppID != oldValue else { return }
            selectedAppLeftovers = []
            uncheckedLeftovers = []
        }
    }
    /// What the index found, the selected app's leftovers and the ones unchecked.
    var appInfos: [AppInfo] = []
    public internal(set) var selectedAppLeftovers: [Leftover] = []
    var uncheckedLeftovers: Set<String> = []
    var hasLoadedApps = false
    private let session: CleanSession
    private let events: EventLog
    private let dependencies: Dependencies?

    /// The real app lists what is installed; previews, without dependencies, show `samples`.
    init(session: CleanSession, events: EventLog, samples: [InstalledApp], _ dependencies: Dependencies?) {
        self.session = session
        self.events = events
        self.dependencies = dependencies
        apps = dependencies == nil ? samples : []
        selectedAppID = samples.first?.id
    }

    public var selectedApp: InstalledApp? { apps.first { $0.id == selectedAppID } }

    public var unusedAppsCount: Int { apps.filter(\.isUnused).count }

    /// Not opened for this long: the orange "Unused" badge. Nothing is removed because of it.
    static let unusedAfter: TimeInterval = 180 * 86_400
    static var unusedCaption: String { loc("not opened for 6+ months") }
    private static let tints: [Color] = [.teal, .blue, .pink, .orange, .purple, .green, .indigo, .mint]

    public func startLoadingApps() {
        Task { await loadApps() }
    }

    /// Reads the installed apps off the main thread.
    public func loadApps() async {
        guard let dependencies else { return }
        let index = dependencies.appIndex
        let infos = await Task.detached { index.allApps() }.value
        appInfos = infos
        hasLoadedApps = true
        let now = dependencies.clock.now()
        apps = infos.map { info in
            InstalledApp(
                id: info.id, name: info.name, version: info.version, size: info.size, lastUsed: info.lastUsed,
                isUnused: info.lastUsed.map { now.timeIntervalSince($0) >= Self.unusedAfter } ?? false,
                tint: Self.tint(for: info),
                isReadOnly: info.isApple || info.isSystem, path: info.path, freeableSize: info.freeableSize
            )
        }
        if selectedAppID.map({ id in !apps.contains { $0.id == id } }) ?? true {
            selectedAppID = apps.first?.id
        }
    }

    /// Loads the list the first time the screen opens.
    public func loadAppsIfNeeded() async {
        if !hasLoadedApps { await loadApps() }
    }

    public func startLoadingSelectedAppLeftovers() {
        Task { await loadSelectedAppLeftovers() }
    }

    /// Finds the selected app's leftovers. Those that surely belong to it start checked; what only
    /// its name matched, or another installed app may use, starts unchecked.
    public func loadSelectedAppLeftovers() async {
        guard let dependencies, let info = selectedAppInfo else {
            selectedAppLeftovers = []
            return
        }
        let locator = dependencies.leftoverLocator
        let found = info.isApple || info.isSystem ? [] : await Task.detached { locator.leftovers(for: info) }.value
        guard selectedAppID == info.id else { return }
        selectedAppLeftovers = found.map { $0.compared(for: info, with: appInfos) }
        uncheckedLeftovers = Set(selectedAppLeftovers.filter { !$0.isSelectedByDefault }.map(\.id))
    }

    public func isLeftoverChecked(_ leftover: Leftover) -> Bool {
        !uncheckedLeftovers.contains(leftover.id)
    }

    public func toggleLeftover(_ leftover: Leftover) {
        if uncheckedLeftovers.contains(leftover.id) {
            uncheckedLeftovers.remove(leftover.id)
        } else {
            uncheckedLeftovers.insert(leftover.id)
        }
    }

    /// The app plus its checked leftovers.
    public var uninstallSize: Int64 { uninstallItems.reduce(0) { $0 + $1.size } }

    public var isSelectedAppRunning: Bool {
        guard let dependencies, let info = selectedAppInfo else { return false }
        return dependencies.runningApps.isRunning(bundleID: info.bundleID)
    }

    public var canUninstallSelectedApp: Bool {
        guard dependencies != nil, let app = selectedApp, app.path != nil else { return false }
        return !app.isReadOnly && !isSelectedAppRunning && session.canStart
    }

    /// Asks the app to quit the normal way; it may ask to save first.
    public func quitSelectedApp() {
        guard let dependencies, let info = selectedAppInfo, !info.isApple, !info.isSystem else { return }
        dependencies.runningApps.quit(bundleID: info.bundleID)
        events.record(.appQuit, ["name": info.name, "bundleID": info.bundleID])
    }

    public func requestUninstall() {
        guard canUninstallSelectedApp, let app = selectedApp else { return }
        let count = uninstallItems.count - 1
        let size = uninstallSize.byteString
        session.ask({
            PendingConfirmation(
                kind: .uninstall(appID: app.id),
                title: loc("Uninstall “\(app.name)”?"),
                message: loc("""
                    The app and \(count) of its files (\(size)) go to the Trash. \
                    You can put them back with Undo or from History.
                    """),
                confirmTitle: loc("Uninstall"),
                isDestructive: true
            )
        }, unlessDryRun: startUninstallingSelectedApp)
    }

    public func startUninstallingSelectedApp() {
        guard session.canStart else { return }
        Task { await uninstallSelectedApp() }
    }

    /// The person has confirmed; the Cleaner still checks every path (SPEC-001).
    public func uninstallSelectedApp() async {
        guard canUninstallSelectedApp else { return }
        await session.move(uninstallItems)
    }

    private func removeUninstalledApps(_ paths: [URL]) {
        let moved = Set(paths.map { PathMath.path(of: $0) })
        guard !moved.isEmpty, hasLoadedApps else { return }
        appInfos.removeAll { moved.contains($0.id) }
        apps.removeAll { moved.contains($0.id) }
        selectedAppLeftovers.removeAll { moved.contains($0.id) }
        if selectedAppID.map({ moved.contains($0) }) ?? false {
            selectedAppID = apps.first?.id
        }
    }

    /// The same colour for an app on every launch (`hashValue` changes per process).
    private static func tint(for info: AppInfo) -> Color {
        let seed = (info.bundleID.isEmpty ? info.name : info.bundleID).unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return tints[seed % tints.count]
    }

    private var selectedAppInfo: AppInfo? { appInfos.first { $0.id == selectedAppID } }

    private var uninstallItems: [ScanItem] {
        guard let info = selectedAppInfo else { return [] }
        let leftovers = selectedAppLeftovers
            .filter(isLeftoverChecked)
            .map { ScanItem(path: $0.path, size: $0.freeableSize, category: .appLeftovers, diskSize: $0.size) }
        let app = ScanItem(path: info.path, size: info.freeableSize, category: .other, diskSize: info.size)
        return [app] + leftovers
    }

    func itemsRemoved(_ paths: [URL]) {
        removeUninstalledApps(paths)
    }

    /// The app list is read again on the next scan.
    func itemsRestored() async {}
}
