// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Observation
import SwiftUI

public enum OrphanPhase: Equatable, Sendable {
    case idle
    case searching
    case ready
}

/// The Applications screen (SPEC-007): installed apps and their leftovers, leftovers of removed
/// apps and login items.
@MainActor
@Observable
public final class ApplicationsModel: ItemListingFeature {
    struct Dependencies {
        let appIndex: any AppIndexing
        let leftoverLocator: any LeftoverLocating
        let runningApps: any RunningAppControlling
        let orphanFinder: any OrphanFinding
        let loginItems: any LoginItemListing
        let loginItemSettings: any LoginItemSettingsOpening
        let filePresenter: any FilePresenting
        let clock: any Clock
    }

    public internal(set) var apps: [InstalledApp]
    public var selectedAppID: InstalledApp.ID?
    /// What the index found, the selected app's leftovers and the ones unchecked.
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
                isReadOnly: info.isApple || info.isSystem, path: info.path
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

    /// Finds the selected app's leftovers; all start checked.
    public func loadSelectedAppLeftovers() async {
        guard let dependencies, let info = selectedAppInfo else {
            selectedAppLeftovers = []
            return
        }
        let locator = dependencies.leftoverLocator
        let found = info.isApple || info.isSystem ? [] : await Task.detached { locator.leftovers(for: info) }.value
        guard selectedAppID == info.id else { return }
        selectedAppLeftovers = found
        uncheckedLeftovers = []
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
            selectedAppLeftovers = []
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
            .map { ScanItem(path: $0.path, size: $0.size, category: .appLeftovers) }
        return [ScanItem(path: info.path, size: info.size, category: .other)] + leftovers
    }

    public func startFindingOrphans() {
        guard orphanPhase != .searching else { return }
        Task { await findOrphans() }
    }

    /// Reads ~/Library off the main thread.
    public func findOrphans() async {
        guard let dependencies, orphanPhase != .searching else { return }
        orphanPhase = .searching
        let finder = dependencies.orphanFinder
        orphans = await Task.detached { finder.orphans() }.value
        checkedOrphanPaths = []
        orphanPhase = .ready
    }

    public func isOrphanLeftoverChecked(_ leftover: Leftover) -> Bool {
        checkedOrphanPaths.contains(leftover.id)
    }

    /// Every file of the app is checked.
    public func isOrphanChecked(_ orphan: Orphan) -> Bool {
        orphan.leftovers.allSatisfy(isOrphanLeftoverChecked)
    }

    public func toggleOrphanLeftover(_ leftover: Leftover) {
        if checkedOrphanPaths.contains(leftover.id) {
            checkedOrphanPaths.remove(leftover.id)
        } else {
            checkedOrphanPaths.insert(leftover.id)
        }
    }

    /// Checks every file of the app, or unchecks them all when all are checked.
    public func toggleOrphan(_ orphan: Orphan) {
        let ids = Set(orphan.leftovers.map(\.id))
        if isOrphanChecked(orphan) {
            checkedOrphanPaths.subtract(ids)
        } else {
            checkedOrphanPaths.formUnion(ids)
        }
    }

    var orphansToMove: [ScanItem] {
        orphans.flatMap(\.leftovers)
            .filter(isOrphanLeftoverChecked)
            .map { ScanItem(path: $0.path, size: $0.size, category: .appLeftovers) }
    }

    public var orphansToMoveCount: Int { orphansToMove.count }
    public var orphansToMoveSize: Int64 { orphansToMove.reduce(0) { $0 + $1.size } }

    public func requestMoveOrphansToTrash() {
        guard session.canStart, !orphansToMove.isEmpty else { return }
        let size = orphansToMoveSize.byteString
        session.ask({
            PendingConfirmation(
                kind: .moveOrphansToTrash,
                title: loc("Move \(orphansToMoveCount) leftovers to the Trash?"),
                message: loc("They will free \(size). You can put them back with Undo or from History."),
                confirmTitle: loc("Move to Trash"),
                isDestructive: false
            )
        }, unlessDryRun: startMovingOrphansToTrash)
    }

    public func startMovingOrphansToTrash() {
        guard session.canStart else { return }
        Task { await moveOrphansToTrash() }
    }

    /// The person has confirmed; the Cleaner still checks every path (SPEC-001).
    public func moveOrphansToTrash() async {
        guard session.canStart else { return }
        await session.move(orphansToMove)
    }

    private func removeMovedOrphans(_ paths: [URL]) {
        let moved = Set(paths.map { PathMath.path(of: $0) })
        guard !moved.isEmpty, orphanPhase == .ready else { return }
        orphans = orphans.compactMap { orphan in
            let left = orphan.leftovers.filter { !moved.contains($0.id) }
            return left.isEmpty ? nil : Orphan(bundleID: orphan.bundleID, leftovers: left)
        }
        checkedOrphanPaths.subtract(moved)
    }

    /// Reads the LaunchAgents folders off the main thread.
    public func loadLoginItems() async {
        guard let listing = dependencies?.loginItems else { return }
        loginItems = await Task.detached { listing.loginItems() }.value
    }

    public var loginItemsStartingCount: Int { loginItems.filter(\.startsAtLogin).count }

    public func revealLoginItem(_ item: LoginItem) {
        dependencies?.filePresenter.reveal([item.plist])
    }

    public func openLoginItemSettings() {
        dependencies?.loginItemSettings.openLoginItemSettings()
    }

    func itemsRemoved(_ paths: [URL]) {
        removeUninstalledApps(paths)
        removeMovedOrphans(paths)
    }

    /// Leftovers that came back show again; the app list is read again on the next scan.
    func itemsRestored() async {
        if orphanPhase == .ready { await findOrphans() }
    }
}
