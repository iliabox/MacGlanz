// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// One setting a managed config can pin (SPEC-020 REQ-MDM-01), named as in the JSON file.
public enum ManagedSetting: String, CaseIterable, Sendable {
    case dryRun
    case schedule
    case autoCleanCapBytes
    case ignorePaths
    case language
    case menuBarItem
    case agentStartsAtLogin
    case shredder
}

/// Which settings an administrator has pinned (SPEC-020 REQ-MDM-02).
public protocol ManagedSettingsReporting: Sendable {
    func isManaged(_ setting: ManagedSetting) -> Bool
    var lockedSettings: [ManagedSetting] { get }
}

/// `PreferencesStore` with a managed config overlaid (SPEC-020 REQ-MDM-02/03): precedence
/// managed-config.json > MDM managed preferences > user defaults. The MDM-profile layer lands in
/// the app's own defaults domain, so the base store already carries it; this decorator adds
/// the managed file on top. Managed keys are locked: getters return the managed value and
/// setters ignore writes (the UI disables the controls, the CLI exits 1).
public final class ManagedPreferencesStore: PreferencesStore, ManagedSettingsReporting {
    private let base: any PreferencesStore
    private let managed: ManagedConfig?

    public init(base: any PreferencesStore, managed: ManagedConfig? = nil) {
        self.base = base
        self.managed = managed
    }

    /// The managed config this store overlays; nil = nothing managed.
    public var managedConfig: ManagedConfig? { managed }

    /// True when the managed config pins this setting (locked in the UI, REQ-MDM-02).
    public func isManaged(_ setting: ManagedSetting) -> Bool {
        guard let managed else { return false }
        switch setting {
        case .dryRun: return managed.dryRun != nil
        case .schedule: return managed.schedule != nil
        case .autoCleanCapBytes: return managed.autoCleanCapBytes != nil
        case .ignorePaths: return managed.ignorePaths != nil
        case .language: return managed.language != nil
        case .menuBarItem: return managed.menuBarItem != nil
        case .agentStartsAtLogin: return managed.agentStartsAtLogin != nil
        case .shredder: return managed.shredder != nil
        }
    }

    /// Every pinned setting, for the UI's lock notes and `config show`.
    public var lockedSettings: [ManagedSetting] {
        ManagedSetting.allCases.filter { isManaged($0) }
    }

    public var language: AppLanguage { managed?.language ?? base.language }

    /// Makes this launch speak the pinned language; without a pin it does nothing. The app calls it
    /// before its first localized string.
    public func applyManagedLanguage() {
        guard let language = managed?.language else { return }
        ProcessLanguage.use(language)
    }

    public func setLanguage(_ language: AppLanguage) {
        guard !isManaged(.language) else { return }
        base.setLanguage(language)
    }

    public var dryRun: Bool { managed?.dryRun ?? base.dryRun }

    public func setDryRun(_ dryRun: Bool) {
        guard !isManaged(.dryRun) else { return }
        base.setDryRun(dryRun)
    }

    public var showsMenuBarItem: Bool { managed?.menuBarItem ?? base.showsMenuBarItem }

    public func setShowsMenuBarItem(_ shows: Bool) {
        guard !isManaged(.menuBarItem) else { return }
        base.setShowsMenuBarItem(shows)
    }

    public var allowsShredding: Bool { managed?.shredder ?? base.allowsShredding }

    public func setAllowsShredding(_ allows: Bool) {
        guard !isManaged(.shredder) else { return }
        base.setAllowsShredding(allows)
    }

    /// The pinned frequency + auto-clean; the user's `lastRun` is kept.
    public var schedule: ScheduleSettings {
        guard let pinned = managed?.schedule else { return base.schedule }
        return ScheduleSettings(frequency: pinned.frequency, autoClean: pinned.autoClean, lastRun: base.schedule.lastRun)
    }

    /// While the schedule is managed only `lastRun` is stored: it is a fact, not a setting, and
    /// without it every look at the clock would find a run due.
    public func setSchedule(_ schedule: ScheduleSettings) {
        var stored = schedule
        if isManaged(.schedule) {
            stored = base.schedule
            stored.lastRun = schedule.lastRun
        }
        base.setSchedule(stored)
    }

    public var agentStartsAtLogin: Bool { managed?.agentStartsAtLogin ?? base.agentStartsAtLogin }

    public func setAgentStartsAtLogin(_ starts: Bool) {
        guard !isManaged(.agentStartsAtLogin) else { return }
        base.setAgentStartsAtLogin(starts)
    }
}
