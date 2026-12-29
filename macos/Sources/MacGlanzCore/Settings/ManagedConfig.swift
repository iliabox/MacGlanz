// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Why a managed config was rejected (REQ-MDM-04): the whole file is rejected, never partial.
public enum ManagedConfigError: Error, Equatable, Sendable {
    /// A key outside the schema — a typo must surface, not be ignored.
    case unknownKey(String)
    /// The value would loosen safety; managed config may only tighten it (SPEC-020 §7).
    case loosensSafety(String)
    /// Any other decode problem, with the key when known.
    case invalid(String)
}

/// The pinned schedule of a managed config: frequency and auto-clean; `lastRun` stays the user's.
public struct ManagedSchedule: Codable, Sendable, Equatable {
    public var frequency: ScheduleFrequency
    public var autoClean: Bool

    public init(frequency: ScheduleFrequency, autoClean: Bool) {
        self.frequency = frequency
        self.autoClean = autoClean
    }
}

/// The admin-pinned configuration (SPEC-020 REQ-MDM-01). Every key is optional: `nil` = not
/// managed. Precedence: managed-config.json > configuration profile > `defaults write` > user defaults.
public struct ManagedConfig: Codable, Sendable, Equatable {
    public var managed: Bool?
    public var dryRun: Bool?
    public var schedule: ManagedSchedule?
    public var autoCleanCapBytes: Int64?
    public var ignorePaths: [String]?
    public var language: AppLanguage?
    public var menuBarItem: Bool?
    public var agentStartsAtLogin: Bool?
    public var shredder: Bool?

    public init(
        managed: Bool? = nil, dryRun: Bool? = nil, schedule: ManagedSchedule? = nil,
        autoCleanCapBytes: Int64? = nil, ignorePaths: [String]? = nil, language: AppLanguage? = nil,
        menuBarItem: Bool? = nil, agentStartsAtLogin: Bool? = nil, shredder: Bool? = nil
    ) {
        self.managed = managed
        self.dryRun = dryRun
        self.schedule = schedule
        self.autoCleanCapBytes = autoCleanCapBytes
        self.ignorePaths = ignorePaths
        self.language = language
        self.menuBarItem = menuBarItem
        self.agentStartsAtLogin = agentStartsAtLogin
        self.shredder = shredder
    }

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case managed, dryRun, schedule, autoCleanCapBytes, ignorePaths, language, menuBarItem, agentStartsAtLogin, shredder
    }

    /// The key names of the schema, the same in the file and in a profile.
    static let keys = CodingKeys.allCases.map(\.rawValue)

    /// True when this config has a value for the setting.
    public func pins(_ setting: ManagedSetting) -> Bool {
        switch setting {
        case .dryRun: dryRun != nil
        case .schedule: schedule != nil
        case .autoCleanCapBytes: autoCleanCapBytes != nil
        case .ignorePaths: ignorePaths != nil
        case .language: language != nil
        case .menuBarItem: menuBarItem != nil
        case .agentStartsAtLogin: agentStartsAtLogin != nil
        case .shredder: shredder != nil
        }
    }

    /// Without the settings the person can change in the app.
    var withoutPersonalSettings: ManagedConfig {
        ManagedConfig(
            managed: managed, autoCleanCapBytes: autoCleanCapBytes, ignorePaths: ignorePaths, shredder: shredder
        )
    }

    /// The settings the person can change in the app, as starting values.
    var preferenceDefaults: PreferenceDefaults {
        PreferenceDefaults(
            language: language, dryRun: dryRun,
            schedule: schedule.map { ScheduleSettings(frequency: $0.frequency, autoClean: $0.autoClean) },
            menuBarItem: menuBarItem, agentStartsAtLogin: agentStartsAtLogin
        )
    }

    /// This config, with what it leaves open taken from `lower`.
    func filled(from lower: ManagedConfig) -> ManagedConfig {
        ManagedConfig(
            managed: managed ?? lower.managed, dryRun: dryRun ?? lower.dryRun, schedule: schedule ?? lower.schedule,
            autoCleanCapBytes: autoCleanCapBytes ?? lower.autoCleanCapBytes, ignorePaths: ignorePaths ?? lower.ignorePaths,
            language: language ?? lower.language, menuBarItem: menuBarItem ?? lower.menuBarItem,
            agentStartsAtLogin: agentStartsAtLogin ?? lower.agentStartsAtLogin, shredder: shredder ?? lower.shredder
        )
    }

    /// The same strict rules for values from preferences (REQ-MDM-03); a value JSON cannot say is wrong.
    static func validate(preferences: [String: Any]) throws -> ManagedConfig {
        guard JSONSerialization.isValidJSONObject(preferences) else {
            throw ManagedConfigError.invalid("a value is of a type no key takes")
        }
        return try validate(json: JSONSerialization.data(withJSONObject: preferences))
    }

    /// `/Library/Application Support/<bundle-id>/managed-config.json` (REQ-MDM-01): admin-writable;
    /// the app never writes it (REQ-MDM-06).
    public static func defaultFileLocation(bundleID: String = AppConstants.bundleID) -> URL {
        URL(filePath: "/Library/Application Support/\(bundleID)/managed-config.json", directoryHint: .notDirectory)
    }

    /// Strict validation (REQ-MDM-04): any unknown key or wrong-typed value rejects the whole
    /// file, and a value that would loosen safety (e.g. `shredder: true`) is rejected too (§7).
    public static func validate(json data: Data) throws -> ManagedConfig {
        let object: [String: JSONValue]
        do {
            object = try JSONDecoder().decode([String: JSONValue].self, from: data)
        } catch {
            throw ManagedConfigError.invalid(String(describing: error))
        }
        let allowed = Set(CodingKeys.allCases.map(\.rawValue))
        if let key = object.keys.first(where: { !allowed.contains($0) }) {
            throw ManagedConfigError.unknownKey(key)
        }
        let config: ManagedConfig
        do {
            config = try JSONDecoder().decode(ManagedConfig.self, from: data)
        } catch {
            throw ManagedConfigError.invalid(String(describing: error))
        }
        // Managed config can only tighten safety, never loosen it (§7): shredding bypasses
        // the Trash, so pinning it on is refused.
        if config.shredder == true {
            throw ManagedConfigError.loosensSafety("shredder")
        }
        return config
    }
}

/// Reads + validates the managed config file; invalid → nil + warning, never partial (SPEC-020 §5).
public protocol ManagedConfigReading: Sendable {
    /// The validated managed config, or nil when there is none or the file is invalid.
    func managedConfig() -> ManagedConfig?
    /// Why the last read produced nil because of a problem (missing files are not warnings).
    var lastWarning: String? { get }
    /// The pinned settings that come from a profile or `defaults write`, not from the file.
    var profileSettings: [ManagedSetting] { get }
}

extension ManagedConfigReading {
    public var profileSettings: [ManagedSetting] { [] }
}
