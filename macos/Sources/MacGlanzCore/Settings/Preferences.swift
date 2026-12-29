// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// The languages MacGlanz ships in (CON-04, REQ-UI-12), plus following the system.
public enum AppLanguage: String, CaseIterable, Identifiable, Sendable, Codable {
    case system
    case english = "en"
    case ukrainian = "uk"
    case portuguese = "pt-PT"
    case spanish = "es"
    case french = "fr"
    case german = "de"
    case italian = "it"

    public var id: String { rawValue }

    /// The language code macOS uses; nil follows the system.
    public var code: String? { self == .system ? nil : rawValue }

    /// The language's name in that language; empty for `.system`, which the UI names.
    public var nativeName: String {
        switch self {
        case .system: ""
        case .english: "English"
        case .ukrainian: "Українська"
        case .portuguese: "Português (Portugal)"
        case .spanish: "Español"
        case .french: "Français"
        case .german: "Deutsch"
        case .italian: "Italiano"
        }
    }

    /// The one of the app's languages that macOS picks for this list of preferred ones; English when none fits.
    public static func resolved(from preferred: [String]) -> AppLanguage {
        let codes = allCases.compactMap(\.code)
        return Bundle.preferredLocalizations(from: codes, forPreferences: preferred).first
            .flatMap(AppLanguage.init(rawValue:)) ?? .english
    }

    /// The language MacGlanz speaks, as a separate program sees it: a language an administrator pinned,
    /// else what macOS picks from the app's domain.
    public static func ofApp(pinned: AppLanguage?, domain: String = DefaultsPreferencesStore.appDomain) -> AppLanguage {
        guard let pinned else { return resolved(from: preferredLanguages(ofDomain: domain)) }
        guard pinned == .system else { return pinned }
        let global = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)
        return resolved(from: global?[DefaultsPreferencesStore.appleLanguagesKey] as? [String] ?? [])
    }

    /// The languages a program of another defaults domain prefers, for the menu bar agent: the choice in
    /// MacGlanz's Settings or in System Settings for MacGlanz, else the system's list.
    public static func preferredLanguages(ofDomain domain: String = DefaultsPreferencesStore.appDomain) -> [String] {
        CFPreferencesAppSynchronize(domain as CFString)
        return CFPreferencesCopyAppValue(DefaultsPreferencesStore.appleLanguagesKey as CFString, domain as CFString)
            as? [String] ?? Locale.preferredLanguages
    }
}

/// The language of the running program only; nothing is saved.
public enum ProcessLanguage {
    /// Overrides `AppleLanguages` in the in-memory argument domain, which outranks what is saved
    /// for the app. `.system` puts the system's list there. macOS reads it for the first
    /// localized string, so call this before that.
    public static func use(_ language: AppLanguage, defaults: UserDefaults = .standard) {
        let key = DefaultsPreferencesStore.appleLanguagesKey
        var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments[key] = language.code.map { [$0] } ?? defaults.persistentDomain(forName: UserDefaults.globalDomain)?[key]
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
    }
}

/// The language the app speaks.
public protocol LanguagePreference: Sendable {
    /// The language picked in Settings; it applies from the next launch.
    var language: AppLanguage { get }
    func setLanguage(_ language: AppLanguage)
}

/// What protects files from a clean or a shred.
public protocol SafetyPreferences: Sendable {
    /// When on, Clean only checks and shows what would go to the Trash (REQ-SAF-04).
    var dryRun: Bool { get }
    func setDryRun(_ dryRun: Bool)
    /// The Shredder (SPEC-001 REQ-SAF-06): off until turned on in Settings.
    var allowsShredding: Bool { get }
    func setAllowsShredding(_ allows: Bool)
}

/// The menu bar item and the agent behind it.
public protocol MenuBarPreferences: Sendable {
    /// The menu bar item (SPEC-010): off until the person turns it on.
    var showsMenuBarItem: Bool { get }
    func setShowsMenuBarItem(_ shows: Bool)
    /// The separate menu bar agent starts at login only when the person turned it on (REQ-MBA-05).
    var agentStartsAtLogin: Bool { get }
    func setAgentStartsAtLogin(_ starts: Bool)
}

/// The automatic scan.
public protocol SchedulePreference: Sendable {
    /// The schedule (SPEC-013).
    var schedule: ScheduleSettings { get }
    func setSchedule(_ schedule: ScheduleSettings)
}

/// The folders Similar Photos searches in the regular edition (SPEC-017 REQ-PHO-08).
public protocol PhotoFolderPreference: Sendable {
    /// Paths; empty means ~/Pictures.
    var photoFolders: [String] { get }
    func setPhotoFolders(_ paths: [String])
}

/// The user's settings that change how MacGlanz behaves (docs/04 v0.1).
public protocol PreferencesStore: LanguagePreference, MenuBarPreferences, SafetyPreferences, SchedulePreference,
    PhotoFolderPreference {}

/// Quits and starts MacGlanz again, so a new language takes effect.
public protocol AppRelaunching: Sendable {
    @MainActor func relaunch()
}

/// The part of `UserDefaults` the preferences use, so tests can keep them in memory. Typed
/// accessors only: each key holds one plist type, so there is no `Any` to cast at the call site.
public protocol PreferenceValues: Sendable {
    func stringValue(forKey key: String) -> String?
    func boolValue(forKey key: String) -> Bool?
    func dataValue(forKey key: String) -> Data?
    func stringArrayValue(forKey key: String) -> [String]?
    func setValue(_ value: String?, forKey key: String)
    func setValue(_ value: Bool, forKey key: String)
    func setValue(_ value: Data?, forKey key: String)
    func setValue(_ value: [String]?, forKey key: String)
    func removeObject(forKey key: String)
}

extension UserDefaults: PreferenceValues {
    public func stringValue(forKey key: String) -> String? { object(forKey: key) as? String }
    public func boolValue(forKey key: String) -> Bool? { object(forKey: key) as? Bool }
    public func dataValue(forKey key: String) -> Data? { object(forKey: key) as? Data }
    public func stringArrayValue(forKey key: String) -> [String]? { object(forKey: key) as? [String] }
    public func setValue(_ value: String?, forKey key: String) { set(value, forKey: key) }
    public func setValue(_ value: Bool, forKey key: String) { set(value, forKey: key) }
    public func setValue(_ value: Data?, forKey key: String) { set(value, forKey: key) }
    public func setValue(_ value: [String]?, forKey key: String) { set(value, forKey: key) }
}

/// What `defaults write` set under the managed-config key names (SPEC-020 REQ-MDM-03): where the
/// person has not chosen yet, this applies. It locks nothing.
public struct PreferenceDefaults: Sendable, Equatable {
    public var language: AppLanguage?
    public var dryRun: Bool?
    public var schedule: ScheduleSettings?
    public var menuBarItem: Bool?
    public var agentStartsAtLogin: Bool?

    public init(
        language: AppLanguage? = nil, dryRun: Bool? = nil, schedule: ScheduleSettings? = nil,
        menuBarItem: Bool? = nil, agentStartsAtLogin: Bool? = nil
    ) {
        self.language = language
        self.dryRun = dryRun
        self.schedule = schedule
        self.menuBarItem = menuBarItem
        self.agentStartsAtLogin = agentStartsAtLogin
    }
}

/// Preferences in the app's own defaults domain.
public final class DefaultsPreferencesStore: PreferencesStore {
    public static let languageKey = "MacGlanzLanguage"
    public static let dryRunKey = "MacGlanzDryRun"
    public static let menuBarKey = "MacGlanzMenuBarItem"
    public static let shredderKey = "MacGlanzShredder"
    public static let scheduleKey = "MacGlanzSchedule"
    public static let agentLoginKey = "MacGlanzAgentStartsAtLogin"
    public static let photoFoldersKey = "MacGlanzPhotoFolders"

    /// The key macOS reads for an app's own language list.
    static let appleLanguagesKey = "AppleLanguages"

    private let values: any PreferenceValues
    private let defaults: PreferenceDefaults

    public init(values: any PreferenceValues = UserDefaults.standard, defaults: PreferenceDefaults = PreferenceDefaults()) {
        self.values = values
        self.defaults = defaults
    }

    /// Makes this launch speak the `defaults write` language while the person has not chosen one. The
    /// app calls it before its first localized string.
    public func applyDefaultLanguage() {
        guard values.stringValue(forKey: Self.languageKey) == nil, let language = defaults.language else { return }
        ProcessLanguage.use(language)
    }

    /// The defaults domain of the app.
    public static let appDomain = "dev.aistra.macglanz"

    /// The app's settings for a separate program such as `macglanz-cli`, whose own domain is another one.
    public static func shared(
        ownBundleID: String? = Bundle.main.bundleIdentifier, defaults: PreferenceDefaults = PreferenceDefaults()
    ) -> DefaultsPreferencesStore {
        let values = suiteName(ownBundleID: ownBundleID).flatMap(UserDefaults.init(suiteName:)) ?? .standard
        return DefaultsPreferencesStore(values: values, defaults: defaults)
    }

    /// nil inside the app itself: macOS does not open a program's own domain by name.
    public static func suiteName(ownBundleID: String?, domain: String = appDomain) -> String? {
        ownBundleID == domain ? nil : domain
    }

    public var language: AppLanguage {
        values.stringValue(forKey: Self.languageKey).flatMap(AppLanguage.init(rawValue:)) ?? defaults.language ?? .system
    }

    public var dryRun: Bool { values.boolValue(forKey: Self.dryRunKey) ?? defaults.dryRun ?? false }

    /// Sets `AppleLanguages` in MacGlanz's own domain only; the system's list is never changed.
    public func setLanguage(_ language: AppLanguage) {
        guard let code = language.code else {
            // With a written default, "system" has to be kept as a choice, or the default would return.
            values.setValue(defaults.language == nil ? nil : language.rawValue, forKey: Self.languageKey)
            values.removeObject(forKey: Self.appleLanguagesKey)
            return
        }
        values.setValue(code, forKey: Self.languageKey)
        values.setValue([code], forKey: Self.appleLanguagesKey)
    }

    public var showsMenuBarItem: Bool { values.boolValue(forKey: Self.menuBarKey) ?? defaults.menuBarItem ?? false }

    public var allowsShredding: Bool { values.boolValue(forKey: Self.shredderKey) ?? false }

    public func setAllowsShredding(_ allows: Bool) {
        values.setValue(allows, forKey: Self.shredderKey)
    }

    public var schedule: ScheduleSettings {
        guard let data = values.dataValue(forKey: Self.scheduleKey) else { return defaults.schedule ?? ScheduleSettings() }
        return (try? JSONDecoder().decode(ScheduleSettings.self, from: data)) ?? ScheduleSettings()
    }

    public func setSchedule(_ schedule: ScheduleSettings) {
        values.setValue(try? JSONEncoder().encode(schedule), forKey: Self.scheduleKey)
    }

    public func setShowsMenuBarItem(_ shows: Bool) {
        values.setValue(shows, forKey: Self.menuBarKey)
    }

    public var agentStartsAtLogin: Bool { values.boolValue(forKey: Self.agentLoginKey) ?? defaults.agentStartsAtLogin ?? false }

    public func setAgentStartsAtLogin(_ starts: Bool) {
        values.setValue(starts, forKey: Self.agentLoginKey)
    }

    public func setDryRun(_ dryRun: Bool) {
        values.setValue(dryRun, forKey: Self.dryRunKey)
    }

    public var photoFolders: [String] { values.stringArrayValue(forKey: Self.photoFoldersKey) ?? [] }

    public func setPhotoFolders(_ paths: [String]) {
        values.setValue(paths.isEmpty ? nil : paths, forKey: Self.photoFoldersKey)
    }
}

/// How often a scheduled run happens (SPEC-013).
public enum ScheduleFrequency: String, Codable, Sendable, CaseIterable {
    case off
    case daily
    case weekly

    /// Time between runs; nil when off.
    public var interval: TimeInterval? {
        switch self {
        case .off: nil
        case .daily: 86_400
        case .weekly: 7 * 86_400
        }
    }

    /// Due once the interval has passed since the last run; runs missed meanwhile count once.
    public func isDue(lastRun: Date?, now: Date) -> Bool {
        guard let interval else { return false }
        guard let lastRun else { return true }
        return now.timeIntervalSince(lastRun) >= interval
    }
}

/// The schedule as stored (SPEC-013 §4): off and without auto-clean until the person changes it.
public struct ScheduleSettings: Codable, Sendable, Equatable {
    public var frequency: ScheduleFrequency
    /// A separate opt-in; only safe rules, within the cap.
    public var autoClean: Bool
    public var lastRun: Date?

    public init(frequency: ScheduleFrequency = .off, autoClean: Bool = false, lastRun: Date? = nil) {
        self.frequency = frequency
        self.autoClean = autoClean
        self.lastRun = lastRun
    }
}
