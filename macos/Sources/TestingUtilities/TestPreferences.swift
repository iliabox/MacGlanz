// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// Key-value preferences kept in memory, in place of the real defaults. Each key holds one
/// typed value like the real defaults hold one plist type; the lock makes every access safe
/// across threads.
public final class InMemoryPreferenceValues: PreferenceValues, @unchecked Sendable {
    private enum StoredValue: Sendable {
        case string(String)
        case bool(Bool)
        case data(Data)
        case stringArray([String])
    }

    private let lock = NSLock()
    private var values: [String: StoredValue] = [:]

    public init() {}

    public func stringValue(forKey key: String) -> String? {
        lock.withLock { values[key] }.flatMap { if case .string(let value) = $0 { value } else { nil } }
    }

    public func boolValue(forKey key: String) -> Bool? {
        lock.withLock { values[key] }.flatMap { if case .bool(let value) = $0 { value } else { nil } }
    }

    public func dataValue(forKey key: String) -> Data? {
        lock.withLock { values[key] }.flatMap { if case .data(let value) = $0 { value } else { nil } }
    }

    public func stringArrayValue(forKey key: String) -> [String]? {
        lock.withLock { values[key] }.flatMap { if case .stringArray(let value) = $0 { value } else { nil } }
    }

    public func setValue(_ value: String?, forKey key: String) {
        lock.withLock { values[key] = value.map { .string($0) } }
    }

    public func setValue(_ value: Bool, forKey key: String) {
        lock.withLock { values[key] = .bool(value) }
    }

    public func setValue(_ value: Data?, forKey key: String) {
        lock.withLock { values[key] = value.map { .data($0) } }
    }

    public func setValue(_ value: [String]?, forKey key: String) {
        lock.withLock { values[key] = value.map { .stringArray($0) } }
    }

    public func removeObject(forKey key: String) {
        lock.withLock { values[key] = nil }
    }
}

/// Preferences in memory, for the model's tests.
public final class InMemoryPreferencesStore: PreferencesStore {
    private let folders = Mutex<[String]>([])
    public var photoFolders: [String] { folders.withLock { $0 } }

    public func setPhotoFolders(_ paths: [String]) {
        folders.withLock { $0 = paths }
    }

    private struct Values {
        var language: AppLanguage
        var dryRun: Bool
        var menuBar = false
        var shredder = false
        var schedule = ScheduleSettings()
        var agentLogin = false
    }

    private let state: Mutex<Values>

    public init(language: AppLanguage = .system, dryRun: Bool = false) {
        state = Mutex(Values(language: language, dryRun: dryRun))
    }

    public var showsMenuBarItem: Bool { state.withLock { $0.menuBar } }
    public func setShowsMenuBarItem(_ shows: Bool) { state.withLock { $0.menuBar = shows } }

    public var allowsShredding: Bool { state.withLock { $0.shredder } }
    public func setAllowsShredding(_ allows: Bool) { state.withLock { $0.shredder = allows } }

    public var schedule: ScheduleSettings { state.withLock { $0.schedule } }
    public func setSchedule(_ schedule: ScheduleSettings) { state.withLock { $0.schedule = schedule } }

    public var agentStartsAtLogin: Bool { state.withLock { $0.agentLogin } }
    public func setAgentStartsAtLogin(_ starts: Bool) { state.withLock { $0.agentLogin = starts } }

    public var language: AppLanguage { state.withLock { $0.language } }
    public var dryRun: Bool { state.withLock { $0.dryRun } }

    public func setLanguage(_ language: AppLanguage) { state.withLock { $0.language = language } }
    public func setDryRun(_ dryRun: Bool) { state.withLock { $0.dryRun = dryRun } }
}

/// Counts restart requests instead of quitting the test runner.
public final class SpyRelauncher: AppRelaunching {
    private let count = Mutex(0)

    public init() {}

    public var relaunchCount: Int { count.withLock { $0 } }

    public func relaunch() { count.withLock { $0 += 1 } }
}
