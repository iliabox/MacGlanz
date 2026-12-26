// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Observation

extension AppLanguage {
    /// What the picker shows: each language in its own name, "Same as System" localized.
    public var title: String {
        self == .system ? loc("Same as System") : nativeName
    }
}

/// Settings (SPEC-009 to SPEC-020): language, dry run, what the managed config pins, plugin rules,
/// the menu bar item, the Shredder switch and the ignore list.
@MainActor
@Observable
public final class SettingsModel {
    struct Dependencies {
        let preferences: any LanguagePreference & MenuBarPreferences & SafetyPreferences
        let managedSettings: any ManagedSettingsReporting
        let relauncher: any AppRelaunching
        /// Nil when this build has no agent inside.
        let agentLoginItem: (any AgentLoginItemControlling)?
        let ignoreStore: any IgnoreListStore
        let rulePlugins: [PluginInfo]
        /// How many rules the app runs with (bundled plus plugins, minus neverAuto).
        let ruleCount: Int
        let homeDirectory: URL
    }

    /// The language picked here; `launchLanguage` is the one this run started with.
    public internal(set) var language: AppLanguage = .system
    let launchLanguage: AppLanguage
    /// The menu bar item (SPEC-010): shown only when turned on.
    public internal(set) var showsMenuBarItem = false
    /// The agent's start-at-login switch (REQ-MBA-05) and its last activation error, if any.
    public internal(set) var agentStartsAtLogin = false
    public internal(set) var agentLoginItemError: String?
    /// The Shredder is shown only when turned on.
    public internal(set) var allowsShredding = false
    /// Ignored paths, with `~` for the home folder (REQ-SAF-03).
    public internal(set) var ignoredPaths: [String] = []
    private let session: CleanSession
    private let events: EventLog
    private let dependencies: Dependencies?

    init(session: CleanSession, events: EventLog, _ dependencies: Dependencies?) {
        self.session = session
        self.events = events
        self.dependencies = dependencies
        let language = dependencies?.preferences.language ?? .system
        self.language = language
        launchLanguage = language
        showsMenuBarItem = dependencies?.preferences.showsMenuBarItem ?? false
        agentStartsAtLogin = dependencies?.preferences.agentStartsAtLogin ?? false
        allowsShredding = dependencies?.preferences.allowsShredding ?? false
        refreshIgnoredPaths()
    }

    /// True when the picked language differs from the one this run started with.
    public var languageNeedsRestart: Bool { language != launchLanguage }

    public func setLanguage(_ language: AppLanguage) {
        dependencies?.preferences.setLanguage(language)
        self.language = language
        events.record(.settingsChanged, ["setting": "language", "value": language.code ?? "system"])
    }

    public func restartToApplyLanguage() {
        dependencies?.relauncher.relaunch()
    }

    public func setDryRun(_ dryRun: Bool) {
        dependencies?.preferences.setDryRun(dryRun)
        session.isDryRun = dryRun
        events.record(.settingsChanged, ["setting": "dryRun", "value": "\(dryRun)"])
    }

    /// True when the managed config (managed-config.json / MDM) pins this setting.
    public func isSettingManaged(_ setting: ManagedSetting) -> Bool {
        dependencies?.managedSettings.isManaged(setting) ?? false
    }

    /// The settings the managed config pins, for `macglanz-cli config show` parity in the UI.
    public var managedSettings: [ManagedSetting] {
        dependencies?.managedSettings.lockedSettings ?? []
    }

    /// The plugin rule files found in the rules.d directories; empty when none are installed.
    public var loadedPluginRules: [PluginInfo] {
        dependencies?.rulePlugins ?? []
    }

    /// How many rules the app currently runs with (bundled + plugins, minus neverAuto).
    public var junkRuleCount: Int {
        dependencies?.ruleCount ?? 0
    }

    /// The user's plugin directory, shown as the hint where to add rule files.
    public var userPluginDirectoryPath: String {
        let home = dependencies?.homeDirectory ?? URL(filePath: "/", directoryHint: .isDirectory)
        return home
            .appending(path: "Library/Application Support/\(AppConstants.bundleID)/rules.d", directoryHint: .isDirectory)
            .path
    }

    public func setShowsMenuBarItem(_ shows: Bool) {
        // The menu bar extra writes its state back on its own; that is not a change.
        guard shows != showsMenuBarItem else { return }
        dependencies?.preferences.setShowsMenuBarItem(shows)
        showsMenuBarItem = shows
        events.record(.settingsChanged, ["setting": "menuBarItem", "value": "\(shows)"])
    }

    /// The separate agent's start-at-login switch (REQ-MBA-05): stored, and activation goes
    /// through the injected port (SMAppService in production). Logged like every setting.
    public func setAgentStartsAtLogin(_ starts: Bool) {
        guard !isSettingManaged(.agentStartsAtLogin) else { return }
        let applied = registerAgent(starts)
        dependencies?.preferences.setAgentStartsAtLogin(applied)
        agentStartsAtLogin = applied
        events.record(.settingsChanged, ["setting": "agentStartsAtLogin", "value": "\(applied)"])
    }

    /// False when this build has no agent inside (`swift run`, the Mac App Store edition).
    public var canStartAgentAtLogin: Bool { dependencies?.agentLoginItem != nil }

    /// A managed config decides in place of the person (SPEC-020); without one nothing happens here.
    public func applyManagedAgentSetting() {
        guard isSettingManaged(.agentStartsAtLogin), let item = dependencies?.agentLoginItem,
              item.isRegistered != agentStartsAtLogin
        else { return }
        _ = registerAgent(agentStartsAtLogin)
    }

    /// Returns what really applies now, so the switch never shows a registration that failed.
    private func registerAgent(_ starts: Bool) -> Bool {
        agentLoginItemError = nil
        guard let item = dependencies?.agentLoginItem else { return starts }
        do {
            try item.setRegistered(starts)
            return starts
        } catch AgentLoginItemError.needsApproval {
            agentLoginItemError = loc("Allow \(BuildFlavor.appName) in System Settings → General → Login Items.")
            return starts
        } catch {
            agentLoginItemError = error.localizedDescription
            return item.isRegistered
        }
    }

    public func setAllowsShredding(_ allows: Bool) {
        dependencies?.preferences.setAllowsShredding(allows)
        allowsShredding = allows
        events.record(.settingsChanged, ["setting": "shredder", "value": "\(allows)"])
    }

    /// Reads the ignored paths again for Settings, with `~` for the home folder.
    func refreshIgnoredPaths() {
        guard let dependencies else { return }
        ignoredPaths = dependencies.ignoreStore.current.paths.map {
            PathMath.abbreviatingHome(URL(filePath: $0), homeDirectory: dependencies.homeDirectory)
        }
    }

    /// Takes a path off the ignore list (`~` paths as `ignoredPaths` shows them, or absolute).
    /// It shows up again from the next scan.
    public func stopIgnoring(_ path: String) {
        guard let dependencies else { return }
        let absolute = PathMath.expandingTilde(path, homeDirectory: dependencies.homeDirectory)
        do {
            try dependencies.ignoreStore.remove(path: absolute)
        } catch {
            session.warnings.append(loc("The ignore list could not be saved."))
        }
        refreshIgnoredPaths()
    }
}
