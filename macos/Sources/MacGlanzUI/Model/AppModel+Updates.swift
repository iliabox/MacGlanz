// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Where the manual update check is.
public enum UpdateCheckState: Equatable, Sendable {
    case idle
    case checking
    case done(UpdateCheckResult)
}

/// App updates (SPEC-007 REQ-APP-06, owner decision 5A): only when the person asks, each
/// installed app's own update feed is read; newer versions are listed with Open App, so the app
/// updates itself. MacGlanz downloads and installs nothing and never checks on its own.
extension AppModel {
    public func checkForUpdates() async {
        guard let services, updateCheck != .checking else { return }
        updateCheck = .checking
        await loadAppsIfNeeded()
        let paths = apps.compactMap(\.path)
        let checker = services.updateChecker
        updateCheck = .done(await checker.check(appsAt: paths))
    }

    /// Opens only an app this check reported.
    public func openApp(for update: AppUpdate) {
        guard let services, case .done(let result) = updateCheck, result.updates.contains(update) else { return }
        services.appOpener.openApp(at: update.appPath)
    }
}
