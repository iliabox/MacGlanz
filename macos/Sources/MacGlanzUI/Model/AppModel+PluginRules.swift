// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Settings → Rules (SPEC-019 REQ-RUL-11): the loaded plugin rule files with their metadata.
extension AppModel {
    /// The plugin rule files found in the rules.d directories; empty when none are installed.
    public var loadedPluginRules: [PluginInfo] {
        services?.rulePlugins ?? []
    }

    /// How many rules the app currently runs with (bundled + plugins, minus neverAuto).
    public var junkRuleCount: Int {
        services?.junkRules.all.count ?? 0
    }

    /// The user's plugin directory, shown as the hint where to add rule files.
    public var userPluginDirectoryPath: String {
        let home = services?.homeDirectory ?? URL(filePath: "/", directoryHint: .isDirectory)
        return home
            .appending(path: "Library/Application Support/\(AppConstants.bundleID)/rules.d", directoryHint: .isDirectory)
            .path
    }
}
