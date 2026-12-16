// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import SwiftUI

/// Applications (SPEC-007), with the owner's decisions: Apple and system apps are shown read
/// only; a running app must be quit first (the normal way, like ⌘Q); every leftover is listed
/// and checked, any can be unchecked; the app and the checked leftovers go to the Trash in one
/// Cleaner operation, confirmed, with History and Undo.
extension AppModel {
    /// Not opened for this long: the orange "Unused" badge. Nothing is removed because of it.
    static let unusedAfter: TimeInterval = 180 * 86_400
    private static let tints: [Color] = [.teal, .blue, .pink, .orange, .purple, .green, .indigo, .mint]

    public func startLoadingApps() {
        Task { await loadApps() }
    }

    /// Reads the installed apps off the main thread.
    public func loadApps() async {
        guard let services else { return }
        let index = services.appIndex
        let infos = await Task.detached { index.allApps() }.value
        appInfos = infos
        hasLoadedApps = true
        let now = services.clock.now()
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
        guard let services, let info = selectedAppInfo else {
            selectedAppLeftovers = []
            return
        }
        let locator = services.leftoverLocator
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
        guard let services, let info = selectedAppInfo else { return false }
        return services.runningApps.isRunning(bundleID: info.bundleID)
    }

    public var canUninstallSelectedApp: Bool {
        guard services != nil, let app = selectedApp, app.path != nil else { return false }
        return !app.isReadOnly && !isSelectedAppRunning && !isCleaning && !isScanning
    }

    /// Asks the app to quit the normal way; it may ask to save first.
    public func quitSelectedApp() {
        guard let services, let info = selectedAppInfo, !info.isApple, !info.isSystem else { return }
        services.runningApps.quit(bundleID: info.bundleID)
        logEvent(.appQuit, ["name": info.name, "bundleID": info.bundleID])
    }

    public func requestUninstall() {
        guard canUninstallSelectedApp, let app = selectedApp else { return }
        // A check moves nothing, so it needs no question.
        if isDryRun { return startUninstallingSelectedApp() }
        let count = uninstallItems.count - 1
        let size = uninstallSize.byteString
        pendingConfirmation = PendingConfirmation(
            kind: .uninstall(appID: app.id),
            title: loc("Uninstall “\(app.name)”?"),
            message: loc("The app and \(count) of its files (\(size)) go to the Trash. You can put them back with Undo or from History."),
            confirmTitle: loc("Uninstall"),
            isDestructive: true
        )
    }

    public func startUninstallingSelectedApp() {
        guard services != nil, !isScanning, !isCleaning else { return }
        Task { await uninstallSelectedApp() }
    }

    /// The person has confirmed; the Cleaner still checks every path (SPEC-001).
    public func uninstallSelectedApp() async {
        guard let services, canUninstallSelectedApp else { return }
        await moveToTrash(uninstallItems, using: services)
    }

    /// Called when a clean finishes: an app whose bundle went to the Trash leaves the list.
    func removeUninstalledApps(_ paths: [URL]) {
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
}
