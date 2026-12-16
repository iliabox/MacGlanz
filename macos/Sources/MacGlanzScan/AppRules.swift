// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// The well-known rule locations: the bundled rules plus the two plugin directories
/// (SPEC-019 REQ-RUL-10).
public enum AppRules {
    /// The app's bundle id, used for the Application Support subfolder, like the history,
    /// audit and policy stores (`FileHistoryStore.defaultLocation`).
    public static let bundleID = AppConstants.bundleID

    /// The plugin rule directories, highest priority first: the admin-writable system dir,
    /// then the user's dir (SPEC-019 REQ-RUL-10).
    public static func pluginDirectories(homeDirectory: URL, bundleID: String = AppRules.bundleID) -> [URL] {
        [
            URL(filePath: "/Library/Application Support/\(bundleID)/rules.d", directoryHint: .isDirectory),
            homeDirectory.appending(path: "Library/Application Support/\(bundleID)/rules.d", directoryHint: .isDirectory)
        ]
    }

    /// The bundled rules merged with every plugin directory (SPEC-019): plugin rules first,
    /// bundled last. Every loaded plugin file is logged to `audit` as `rule_loaded`.
    public static func loadAll(
        fileSystem: any FileSystemProviding,
        homeDirectory: URL,
        audit: (any AuditLogging)? = nil,
        clock: any Clock = SystemClock(),
        bundleID: String = AppRules.bundleID
    ) -> PluginLoadResult {
        PluginRuleLoader.load(
            bundledDirectory: BundledRules.directory,
            pluginDirectories: pluginDirectories(homeDirectory: homeDirectory, bundleID: bundleID),
            fileSystem: fileSystem, homeDirectory: homeDirectory, audit: audit, clock: clock
        )
    }
}
