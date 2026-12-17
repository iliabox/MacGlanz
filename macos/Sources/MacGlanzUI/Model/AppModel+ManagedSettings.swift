// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// SPEC-020 REQ-MDM-02: which settings the managed config pins — those controls are locked
/// in Settings with the note "Managed by your organization".
extension AppModel {
    /// True when the managed config (managed-config.json / MDM) pins this setting.
    public func isSettingManaged(_ setting: ManagedSetting) -> Bool {
        guard let preferences = services?.preferences as? ManagedPreferencesStore else { return false }
        return preferences.isManaged(setting)
    }

    /// The settings the managed config pins, for `macglanz-cli config show` parity in the UI.
    public var managedSettings: [ManagedSetting] {
        guard let preferences = services?.preferences as? ManagedPreferencesStore else { return [] }
        return preferences.lockedSettings
    }
}
