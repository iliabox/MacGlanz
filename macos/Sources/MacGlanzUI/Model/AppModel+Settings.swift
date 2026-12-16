// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Settings → Language (owner decision): the choice is stored at once and applies after a restart.
extension AppModel {
    /// True when the picked language differs from the one this run started with.
    public var languageNeedsRestart: Bool { language != launchLanguage }

    public func setLanguage(_ language: AppLanguage) {
        services?.preferences.setLanguage(language)
        self.language = language
        logEvent(.settingsChanged, ["setting": "language", "value": language.code ?? "system"])
    }

    public func restartToApplyLanguage() {
        services?.relauncher.relaunch()
    }
}

extension AppLanguage {
    /// What the picker shows: each language in its own name, "Same as System" localized.
    public var title: String {
        self == .system ? loc("Same as System") : nativeName
    }
}

/// Settings → "Only show what would be cleaned" (owner decision, SPEC-001 REQ-SAF-04).
extension AppModel {
    public func setDryRun(_ dryRun: Bool) {
        services?.preferences.setDryRun(dryRun)
        isDryRun = dryRun
        logEvent(.settingsChanged, ["setting": "dryRun", "value": "\(dryRun)"])
    }

    public func cleanActionTitle(dryRun: Bool) -> String {
        dryRun ? loc("Check") : loc("Clean")
    }

    /// The System Junk button: Clean, or Check in dry-run mode.
    public var cleanActionTitle: String { cleanActionTitle(dryRun: isDryRun) }

    /// The Large Files button: Move to Trash, or Check in dry-run mode.
    public var moveFilesActionTitle: String { isDryRun ? loc("Check") : loc("Move to Trash") }
}
