// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzRuntime

/// SPEC-024 REQ-SOL-01: the one engine graph, on real files in a temporary folder. Every clean here
/// is a dry run, so nothing reaches the Trash.
final class RuntimeTests: XCTestCase {
    private var root = URL.temporaryDirectory
    private var home: URL { root.appending(component: "home", directoryHint: .isDirectory) }
    private var support: URL { root.appending(component: "support", directoryHint: .isDirectory) }
    private var managedFile: URL { root.appending(component: "managed.json", directoryHint: .notDirectory) }

    override func setUpWithError() throws {
        root = URL.temporaryDirectory.resolvingSymlinksInPath()
            .appending(component: "runtime-\(UUID().uuidString)", directoryHint: .isDirectory)
        for folder in [home, support] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    /// Stands for a configuration profile and `defaults write`, so no real defaults are read.
    private struct FakePreferences: ManagedPreferenceSource, @unchecked Sendable {
        var forced: [String: Any] = [:]
        var written: [String: Any] = [:]
        func forcedPreferences(_ keys: [String]) -> [String: Any] { forced.filter { keys.contains($0.key) } }
        func writtenPreferences(_ keys: [String]) -> [String: Any] { written.filter { keys.contains($0.key) } }
    }

    private func engine(
        rules: Engine.RuleLoading = .perRequest, auditRetention: TimeInterval? = nil,
        preferences: FakePreferences = FakePreferences()
    ) -> Engine {
        Engine(environment: RuntimeEnvironment(
            homeDirectory: home, supportDirectory: support, managedConfigFile: managedFile,
            managedPreferences: preferences, ruleLoading: rules, auditRetention: auditRetention
        ))
    }

    /// A plugin rule over two files, one of which the admin ignores.
    private func addPluginAndFiles() throws {
        try write("x", to: home.appending(path: "Junk/keep/a.log"))
        try write("x", to: home.appending(path: "Junk/b.log"))
        try write(
            #"{"rules":[{"id":"test.junk","summary":"Test","safety":"safe","rootPath":"~/Junk","pattern":"**"}]}"#,
            to: home.appending(path: "Library/Application Support/\(AppConstants.bundleID)/rules.d/test.json")
        )
    }

    private func scannedNames(_ engine: Engine) async throws -> [String] {
        let scanner = try XCTUnwrap(engine.catalog.scanner(for: "junk", root: home))
        let report = await scanner.scan(ScanContext(roots: [home]))
        return report.items.filter { $0.ruleID == "test.junk" }.map { $0.path.lastPathComponent }.sorted()
    }

    func testPluginRulesReachScansAndPolicy() async throws {
        try addPluginAndFiles()
        for loading in [Engine.RuleLoading.once, .perRequest] {
            let engine = engine(rules: loading)
            let names = try await scannedNames(engine)
            XCTAssertEqual(names, ["b.log", "keep"])
            XCTAssertTrue(engine.smartScanRules().all.contains { $0.id == "test.junk" })
        }
        XCTAssertEqual(engine(rules: .once).loadedRules?.plugins.count, 1)
        XCTAssertNil(engine().loadedRules)
    }

    func testManagedIgnorePathsReachScannersAndCleaner() async throws {
        try addPluginAndFiles()
        try write(#"{"ignorePaths":["~/Junk/keep"]}"#, to: managedFile)
        let engine = engine()

        let names = try await scannedNames(engine)
        XCTAssertEqual(names, ["b.log"])

        let kept = ScanItem(path: home.appending(path: "Junk/keep/a.log"), size: 1, category: .systemJunk)
        var reasons: [SkipReason?] = []
        for await event in engine.cleaner.clean([kept], confirmed: true, dryRun: true, actor: .user) {
            if case .finished(let operation, _) = event { reasons = operation.results.map(\.skipReason) }
        }
        XCTAssertEqual(reasons, [.ignored])
    }

    func testManagedDryRunReachesTheCleaner() async throws {
        try write("x", to: home.appending(path: "Junk/b.log"))
        try write(#"{"dryRun":true}"#, to: managedFile)
        let engine = engine()
        XCTAssertTrue(engine.restrictions.forceDryRun)

        let item = ScanItem(path: home.appending(path: "Junk/b.log"), size: 1, category: .systemJunk)
        var dryRun: Bool?
        for await event in engine.cleaner.clean([item], confirmed: true, dryRun: false, actor: .user) {
            if case .finished(let operation, _) = event { dryRun = operation.dryRun }
        }

        XCTAssertEqual(dryRun, true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: item.path.path(percentEncoded: false)))
    }

    func testStoresLiveInTheSupportFolderAndABrokenManagedFileIsReported() async throws {
        try write("not json", to: managedFile)
        let engine = engine(auditRetention: 60)

        XCTAssertNotNil(engine.managedWarning)
        XCTAssertNil(engine.managed)
        engine.audit.append(AuditEvent(time: Date(), type: .scanStarted, actor: .user))
        try engine.ignore.add(path: home.appending(path: "Junk"))
        let names = try FileManager.default.contentsOfDirectory(atPath: support.path(percentEncoded: false))
        XCTAssertEqual(names.sorted(), ["audit.jsonl", "ignore.json"])
    }

    /// The store the programs put over the person's own settings, here over a dry run turned off.
    private func settings(over engine: Engine) -> ManagedPreferencesStore {
        ManagedPreferencesStore(base: InMemoryPreferencesStore(dryRun: false), managed: engine.managed)
    }

    func testAProfilePinsSettingsAndReachesTheCleaner() {
        let engine = engine(preferences: FakePreferences(forced: [
            "dryRun": true, "language": "de", "schedule": ["frequency": "daily", "autoClean": false],
            "autoCleanCapBytes": 1024, "ignorePaths": ["~/Junk/keep"]
        ]))
        let store = settings(over: engine)

        XCTAssertTrue(store.dryRun)
        XCTAssertEqual(store.language, .german)
        XCTAssertEqual(store.schedule.frequency, .daily)
        XCTAssertEqual(store.lockedSettings, [.dryRun, .schedule, .autoCleanCapBytes, .ignorePaths, .language])
        XCTAssertEqual(engine.restrictions, CleanRestrictions(forceDryRun: true, autoCleanCap: 1024))
        XCTAssertTrue(engine.ignore.current.isIgnored(path: home.appending(path: "Junk/keep/a.log")))
    }

    func testTheFileWinsOverTheProfileWhichWinsOverDefaultsWrite() throws {
        try write(#"{"language":"fr"}"#, to: managedFile)
        let engine = engine(preferences: FakePreferences(
            forced: ["language": "de", "dryRun": true],
            written: ["language": "it", "dryRun": false, "menuBarItem": true]
        ))
        let store = settings(over: engine)

        XCTAssertEqual(store.language, .french)
        XCTAssertTrue(store.dryRun)
        XCTAssertEqual(store.lockedSettings, [.dryRun, .language])
        XCTAssertEqual(engine.managedReader.profileSettings, [.dryRun])
        XCTAssertEqual(engine.preferenceDefaults.menuBarItem, true)
    }

    func testADefaultsWriteAppliesUntilThePersonChoosesAndLocksNothing() {
        let engine = engine(preferences: FakePreferences(written: [
            "dryRun": true, "language": "de", "menuBarItem": true, "agentStartsAtLogin": true,
            "schedule": ["frequency": "daily", "autoClean": false]
        ]))
        let values = InMemoryPreferenceValues()
        let own = DefaultsPreferencesStore(values: values, defaults: engine.preferenceDefaults)
        let store = ManagedPreferencesStore(base: own, managed: engine.managed)

        XCTAssertEqual(store.lockedSettings, [])
        XCTAssertTrue(store.dryRun)
        XCTAssertEqual(store.language, .german)
        XCTAssertTrue(store.showsMenuBarItem)
        XCTAssertTrue(store.agentStartsAtLogin)
        XCTAssertEqual(store.schedule.frequency, .daily)

        store.setDryRun(false)
        store.setLanguage(.system)
        store.setShowsMenuBarItem(false)
        store.setAgentStartsAtLogin(false)
        store.setSchedule(ScheduleSettings(frequency: .off))

        XCTAssertFalse(store.dryRun)
        XCTAssertEqual(store.language, .system)
        XCTAssertFalse(store.showsMenuBarItem)
        XCTAssertFalse(store.agentStartsAtLogin)
        XCTAssertEqual(store.schedule.frequency, .off)
    }

    func testAProfileValueThatLoosensSafetyOrHasTheWrongTypeIsRejectedWhole() {
        for bad: [String: Any] in [["shredder": true], ["language": "tlh"], ["menuBarItem": "yes"], ["ignorePaths": Date()]] {
            let engine = engine(preferences: FakePreferences(forced: bad.merging(["dryRun": true]) { first, _ in first }))

            XCTAssertNil(engine.managed, "\(bad)")
            XCTAssertNotNil(engine.managedWarning, "\(bad)")
        }
    }

    func testABadDefaultsWriteCannotCancelWhatTheProfileForces() {
        let engine = engine(preferences: FakePreferences(forced: ["dryRun": true], written: ["shredder": true]))

        XCTAssertTrue(engine.restrictions.forceDryRun)
        XCTAssertNotNil(engine.managedWarning)
        XCTAssertFalse(settings(over: engine).allowsShredding)
    }

    func testTheSystemReadsOnlyTheNamedKeysOfItsDomain() {
        // A domain of its own, always the same: macOS leaves an empty file for every domain used.
        let domain = "dev.aistra.macglanz.profileprobe"
        UserDefaults.standard.setPersistentDomain(["dryRun": true, "other": 1], forName: domain)
        defer { UserDefaults.standard.removePersistentDomain(forName: domain) }
        let system = SystemManagedPreferences(domain: domain)

        XCTAssertEqual(system.writtenPreferences(["dryRun", "language"]).keys.sorted(), ["dryRun"])
        XCTAssertTrue(system.forcedPreferences(["dryRun"]).isEmpty)
    }
}
