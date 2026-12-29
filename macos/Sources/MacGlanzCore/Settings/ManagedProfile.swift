// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Where an administrator's values outside managed-config.json come from (SPEC-020 REQ-MDM-03):
/// the file's key names in MacGlanz's defaults domain.
public protocol ManagedPreferenceSource: Sendable {
    /// Values a configuration profile forces, which the person cannot change.
    func forcedPreferences(_ keys: [String]) -> [String: Any]
    /// Values written into MacGlanz's domain, as `defaults write` does.
    func writtenPreferences(_ keys: [String]) -> [String: Any]
}

/// The real defaults domain of the app, for the app itself and for the separate programs.
public struct SystemManagedPreferences: ManagedPreferenceSource {
    private let domain: String

    public init(domain: String = DefaultsPreferencesStore.appDomain) {
        self.domain = domain
    }

    public func forcedPreferences(_ keys: [String]) -> [String: Any] {
        guard let defaults else { return [:] }
        return Dictionary(uniqueKeysWithValues: keys.compactMap { key in
            guard defaults.objectIsForced(forKey: key), let value = defaults.object(forKey: key) else { return nil }
            return (key, value)
        })
    }

    /// Read from the domain alone, so a launch argument or a system-wide value is never a pin.
    public func writtenPreferences(_ keys: [String]) -> [String: Any] {
        (UserDefaults.standard.persistentDomain(forName: domain) ?? [:]).filter { keys.contains($0.key) }
    }

    private var defaults: UserDefaults? {
        guard let suite = DefaultsPreferencesStore.suiteName(ownBundleID: Bundle.main.bundleIdentifier, domain: domain)
        else { return .standard }
        return UserDefaults(suiteName: suite)
    }
}

/// The managed file over the profile, key by key (SPEC-020 REQ-MDM-03). `defaults write` pins only what
/// has no control of its own; the rest of it is a default under the person's choice.
public final class LayeredManagedConfigReader: ManagedConfigReading {
    private let file: any ManagedConfigReading
    private let preferences: any ManagedPreferenceSource

    public init(file: any ManagedConfigReading, preferences: any ManagedPreferenceSource) {
        self.file = file
        self.preferences = preferences
    }

    public func managedConfig() -> ManagedConfig? {
        let layers = [file.managedConfig(), forced.config, written.config?.withoutPersonalSettings].compactMap { $0 }
        guard let top = layers.first else { return nil }
        return layers.dropFirst().reduce(top) { $0.filled(from: $1) }
    }

    public var preferenceDefaults: PreferenceDefaults {
        written.config?.preferenceDefaults ?? PreferenceDefaults()
    }

    public var lastWarning: String? {
        let warnings = [file.lastWarning, forced.warning, written.warning].compactMap { $0 }
        return warnings.isEmpty ? nil : warnings.joined(separator: "; ")
    }

    public var profileSettings: [ManagedSetting] {
        let fromFile = file.managedConfig()
        let pinned = managedConfig()
        return ManagedSetting.allCases.filter { pinned?.pins($0) == true && fromFile?.pins($0) != true }
    }

    // Each source is validated on its own: what the person writes must not reject what a profile forces.
    private var forced: (config: ManagedConfig?, warning: String?) {
        Self.validated(preferences.forcedPreferences(ManagedConfig.keys), from: "configuration profile")
    }

    private var written: (config: ManagedConfig?, warning: String?) {
        Self.validated(preferences.writtenPreferences(ManagedConfig.keys), from: "defaults write")
    }

    private static func validated(_ values: [String: Any], from source: String) -> (config: ManagedConfig?, warning: String?) {
        guard !values.isEmpty else { return (nil, nil) }
        do {
            return (try ManagedConfig.validate(preferences: values), nil)
        } catch {
            return (nil, "\(source): \(error)")
        }
    }
}
