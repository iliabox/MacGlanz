// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest

/// SPEC-020: strict managed-config validation and the preferences decorator's precedence
/// managed file > MDM profile > user defaults.
final class ManagedConfigTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)
    private let specJSON = """
    { "managed": true, "dryRun": true,
      "schedule": { "frequency": "daily", "autoClean": false },
      "autoCleanCapBytes": 10737418240, "ignorePaths": ["~/Library/Caches/com.example.SafeToSkip"],
      "language": "de", "menuBarItem": true, "agentStartsAtLogin": false, "shredder": false }
    """

    func testValidateAcceptsTheSpecSchema() throws {
        let config = try ManagedConfig.validate(json: Data(specJSON.utf8))
        XCTAssertEqual(config.managed, true)
        XCTAssertEqual(config.dryRun, true)
        XCTAssertEqual(config.schedule, ManagedSchedule(frequency: .daily, autoClean: false))
        XCTAssertEqual(config.autoCleanCapBytes, 10_737_418_240)
        XCTAssertEqual(config.ignorePaths, ["~/Library/Caches/com.example.SafeToSkip"])
        XCTAssertEqual(config.language, .german)
        XCTAssertEqual(config.menuBarItem, true)
        XCTAssertEqual(config.agentStartsAtLogin, false)
        XCTAssertEqual(config.shredder, false)
    }

    func testUnknownKeyIsRejectedAndNamed() {
        let json = #"{ "managed": true, "dryRun": true, "druRun": true }"#
        XCTAssertThrowsError(try ManagedConfig.validate(json: Data(json.utf8))) { error in
            XCTAssertEqual(error as? ManagedConfigError, .unknownKey("druRun"))
        }
    }

    func testWrongTypedValueIsRejected() {
        let json = #"{ "dryRun": "yes" }"#
        XCTAssertThrowsError(try ManagedConfig.validate(json: Data(json.utf8))) { error in
            guard case .invalid? = error as? ManagedConfigError else {
                return XCTFail("expected .invalid, got \(error)")
            }
        }
        XCTAssertThrowsError(try ManagedConfig.validate(json: Data("not json".utf8)))
    }

    func testManagedShredderTrueIsRejectedAsLooseningSafety() {
        let json = #"{ "shredder": true }"#
        XCTAssertThrowsError(try ManagedConfig.validate(json: Data(json.utf8))) { error in
            XCTAssertEqual(error as? ManagedConfigError, .loosensSafety("shredder"))
        }
    }

    func testManagedOverlaysOnlyPinnedKeys() {
        let base = InMemoryPreferencesStore(language: .english, dryRun: false)
        base.setShowsMenuBarItem(true)
        let managed = ManagedConfig(dryRun: true, language: .german)
        let store = ManagedPreferencesStore(base: base, managed: managed)

        // Managed keys win (REQ-MDM-03 acceptance: the managed file wins and config show says so).
        XCTAssertTrue(store.dryRun)
        XCTAssertEqual(store.language, .german)
        // Unmanaged keys fall back to the user's values.
        XCTAssertTrue(store.showsMenuBarItem)
        XCTAssertFalse(store.allowsShredding)
        XCTAssertEqual(store.schedule, ScheduleSettings())

        XCTAssertEqual(store.lockedSettings, [.dryRun, .language])
        XCTAssertTrue(store.isManaged(.dryRun))
        XCTAssertFalse(store.isManaged(.menuBarItem))
    }

    func testManagedScheduleKeepsTheBaseLastRun() {
        let base = InMemoryPreferencesStore()
        let lastRun = Date(timeIntervalSince1970: 1_800_000_000)
        base.setSchedule(ScheduleSettings(frequency: .off, autoClean: false, lastRun: lastRun))
        let store = ManagedPreferencesStore(
            base: base, managed: ManagedConfig(schedule: ManagedSchedule(frequency: .weekly, autoClean: true))
        )
        XCTAssertEqual(store.schedule.frequency, .weekly)
        XCTAssertTrue(store.schedule.autoClean)
        XCTAssertEqual(store.schedule.lastRun, lastRun)
    }

    func testSettersAreNoOpsForManagedKeys() {
        let base = InMemoryPreferencesStore(language: .english, dryRun: false)
        let store = ManagedPreferencesStore(base: base, managed: ManagedConfig(dryRun: true, language: .german))
        store.setDryRun(false)
        store.setLanguage(.french)
        XCTAssertTrue(store.dryRun)
        XCTAssertEqual(store.language, .german)
        // ...while the base underneath was never touched.
        XCTAssertFalse(base.dryRun)
        XCTAssertEqual(base.language, .english)
        // Unmanaged keys still write through.
        store.setShowsMenuBarItem(true)
        XCTAssertTrue(base.showsMenuBarItem)
    }

    func testWithoutAManagedConfigEveryWriteReachesTheUsersSettings() {
        let base = InMemoryPreferencesStore(language: .english, dryRun: false)
        let store = ManagedPreferencesStore(base: base)
        let schedule = ScheduleSettings(frequency: .weekly, autoClean: true)

        store.setDryRun(true)
        store.setLanguage(.french)
        store.setAllowsShredding(true)
        store.setAgentStartsAtLogin(true)
        store.setSchedule(schedule)

        XCTAssertNil(store.managedConfig)
        XCTAssertEqual(store.lockedSettings, [])
        XCTAssertTrue(base.dryRun, "losing this write would turn a safe check into a real clean")
        XCTAssertEqual(base.language, .french)
        XCTAssertTrue(base.allowsShredding)
        XCTAssertTrue(base.agentStartsAtLogin)
        XCTAssertEqual(base.schedule, schedule)
    }

    func testFullyPinnedConfigLocksEverythingAndAllWritesAreNoOps() {
        let base = InMemoryPreferencesStore(language: .english, dryRun: false)
        base.setShowsMenuBarItem(true)
        base.setAllowsShredding(true)
        base.setAgentStartsAtLogin(true)
        base.setSchedule(ScheduleSettings(frequency: .weekly, autoClean: true))
        let managed = ManagedConfig(
            managed: true, dryRun: true, schedule: ManagedSchedule(frequency: .daily, autoClean: false),
            autoCleanCapBytes: 1024, ignorePaths: ["/managed/only"], language: .german, menuBarItem: false,
            agentStartsAtLogin: false, shredder: false
        )
        let store = ManagedPreferencesStore(base: base, managed: managed)

        // Every getter returns the managed value (REQ-MDM-03).
        XCTAssertTrue(store.dryRun)
        XCTAssertEqual(store.language, .german)
        XCTAssertFalse(store.showsMenuBarItem)
        XCTAssertFalse(store.allowsShredding)
        XCTAssertFalse(store.agentStartsAtLogin)
        XCTAssertEqual(store.schedule.frequency, .daily)
        XCTAssertFalse(store.schedule.autoClean)
        XCTAssertEqual(store.lockedSettings.count, ManagedSetting.allCases.count)

        // Every setter on a managed key is a no-op (REQ-MDM-02).
        store.setDryRun(false)
        store.setLanguage(.french)
        store.setShowsMenuBarItem(true)
        store.setAllowsShredding(true)
        store.setAgentStartsAtLogin(true)
        let lastRun = Date(timeIntervalSince1970: 1_900_000_000)
        store.setSchedule(ScheduleSettings(frequency: .off, autoClean: true, lastRun: lastRun))
        XCTAssertTrue(store.dryRun)
        XCTAssertEqual(store.language, .german)
        XCTAssertFalse(store.showsMenuBarItem)
        XCTAssertFalse(store.allowsShredding)
        XCTAssertFalse(store.agentStartsAtLogin)
        XCTAssertEqual(store.schedule.frequency, .daily)
        // The base underneath was never touched.
        XCTAssertFalse(base.dryRun)
        XCTAssertEqual(base.language, .english)
        XCTAssertTrue(base.showsMenuBarItem)
        XCTAssertTrue(base.allowsShredding)
        XCTAssertTrue(base.agentStartsAtLogin)
        XCTAssertEqual(base.schedule.frequency, .weekly)
        // Except for the time of the last run, which no config can pin.
        XCTAssertEqual(store.schedule.lastRun, lastRun)
    }

    func testManagedConfigCodableRoundTrip() throws {
        let config = ManagedConfig(
            managed: true, dryRun: true, schedule: ManagedSchedule(frequency: .weekly, autoClean: true),
            autoCleanCapBytes: 10_737_418_240, ignorePaths: ["~/Library/Caches/com.example"], language: .german,
            menuBarItem: true, agentStartsAtLogin: false, shredder: false
        )
        let data = try JSONEncoder().encode(config)
        XCTAssertEqual(try JSONDecoder().decode(ManagedConfig.self, from: data), config)
    }

    func testDefaultFileLocationIsTheAdminWritablePath() {
        XCTAssertEqual(
            ManagedConfig.defaultFileLocation().path,
            "/Library/Application Support/dev.aistra.macglanz/managed-config.json"
        )
    }

    func testUnionIgnoreListStoreMergesManagedPaths() throws {
        let stub = StubIgnoreStore()
        try stub.add(path: URL(filePath: "/Users/test/user-ignored"))
        let union = UnionIgnoreListStore(store: stub, extraPaths: ["/Library/Application Support/com.example"], homeDirectory: home)
        XCTAssertTrue(union.current.isIgnored(path: URL(filePath: "/Users/test/user-ignored")))
        XCTAssertTrue(union.current.isIgnored(path: URL(filePath: "/Library/Application Support/com.example/x")))
        XCTAssertFalse(union.current.isIgnored(path: URL(filePath: "/Users/test/other")))
        // The wrapped store's own list is unchanged by the extra paths.
        XCTAssertFalse(stub.current.isIgnored(path: URL(filePath: "/Library/Application Support/com.example/x")))
        // User actions still forward.
        try union.add(path: URL(filePath: "/Users/test/another"))
        XCTAssertTrue(stub.current.isIgnored(path: URL(filePath: "/Users/test/another")))
    }

    func testManagedPathsWithATildeOrATrailingSlashMeanThisPersonsHome() {
        let union = UnionIgnoreListStore(
            store: StubIgnoreStore(), extraPaths: ["~/Library/Caches/com.example.SafeToSkip", "~/Work/"], homeDirectory: home
        )
        XCTAssertTrue(union.current.isIgnored(path: URL(filePath: "/Users/test/Library/Caches/com.example.SafeToSkip/blob")))
        XCTAssertTrue(union.current.isIgnored(path: URL(filePath: "/Users/test/Work/plan.txt")))
        XCTAssertTrue(union.current.containsIgnoredPath(within: URL(filePath: "/Users/test/Library/Caches")))
        XCTAssertFalse(union.current.isIgnored(path: URL(filePath: "/Users/other/Work/plan.txt")))
    }

    /// A fresh in-memory ignore store per test.
    private final class StubIgnoreStore: IgnoreListStore, @unchecked Sendable {
        private var list = IgnoreList()
        var current: IgnoreList { list }
        var isUnreadable: Bool { false }
        func add(path: URL) throws { list = list.adding(path: path) }
        func remove(path: String) throws { list = list.removing(path: path) }
    }
}
