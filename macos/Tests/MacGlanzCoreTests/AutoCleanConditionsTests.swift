// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest

/// SPEC-013: what a rule may require before an automatic clean takes its items. What cannot be
/// told counts against cleaning.
final class AutoCleanConditionsTests: XCTestCase {
    private static let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    private func rules(_ extra: String, root: String = "~/Library/Developer/Xcode/DerivedData") throws -> RuleSet {
        let json = """
        [{"id": "test.rule", "summary": "Test", "safety": "safe", "rootPath": "\(root)", "pattern": "**", \(extra)}]
        """
        return try RuleSet(json: Data(json.utf8), homeDirectory: Self.home)
    }

    private func item(_ path: String = "/Users/test/Library/Developer/Xcode/DerivedData/A") -> ScanItem {
        ScanItem(
            path: URL(filePath: path), size: 1, category: .systemJunk, ruleID: "test.rule",
            fileID: FileIdentity(device: 1, inode: 1)
        )
    }

    private struct Running: ActivityChecking {
        var apps: Set<String> = []
        var processes: Set<String> = []
        var isUnknown = false
        func isAppRunning(bundleID: String) -> Bool? { isUnknown ? nil : apps.contains(bundleID) }
        func isProcessRunning(name: String) -> Bool? { isUnknown ? nil : processes.contains(name) }
    }

    func testDataOfARunningProgramIsOnlyReported() throws {
        let rules = try rules(#""skipWhileRunning": ["com.apple.dt.Xcode"], "skipWhileProcess": ["xcodebuild"]"#)
        let cases: [(Running?, cleaned: Bool)] = [
            (Running(), true),
            (Running(apps: ["com.apple.dt.Xcode"]), false),
            (Running(processes: ["xcodebuild"]), false),
            (Running(isUnknown: true), false),
            (nil, false)
        ]
        for (running, cleaned) in cases {
            let conditions = AutoCleanConditions(activity: running)

            let selection = AutoCleanPolicy().select([item()], rules: rules, conditions: conditions)

            XCTAssertEqual(selection.toClean.isEmpty, !cleaned, "\(String(describing: running))")
            XCTAssertEqual(selection.reportedOnly.isEmpty, cleaned)
        }
    }

    func testARuleWithAMinimumAgeLeavesNewerItems() throws {
        let rules = try rules(#""minAgeDays": 7"#, root: "~/Library/Logs")

        let selection = AutoCleanPolicy().select([item("/Users/test/Library/Logs/App")], rules: rules)

        XCTAssertEqual(selection.toClean, [], "nothing says how old it is")
    }

    private struct Ages: DiskIndexing {
        let newest: Date?
        func size(of path: URL) -> Int64 { 1 }
        func newestChange(of path: URL) -> Date? { newest }
    }

    func testOnlyWhatIsOldEnoughIsTaken() throws {
        let rules = try rules(#""minAgeDays": 7"#, root: "~/Library/Logs")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        for (days, cleaned) in [(8.0, true), (7.0, true), (6.9, false)] {
            let conditions = AutoCleanConditions(index: Ages(newest: now - days * 86_400), now: now)

            let selection = AutoCleanPolicy().select([item("/Users/test/Library/Logs/App")], rules: rules, conditions: conditions)

            XCTAssertEqual(!selection.toClean.isEmpty, cleaned, "\(days)")
        }
    }

    /// A rule file someone added can call anything safe, so what it finds waits for the person.
    func testAPluginRuleIsOnlyReported() throws {
        let plugins = URL(filePath: "/Users/test/rules.d", directoryHint: .isDirectory)
        let store = MockFileStore()
        let json = """
        [{"id": "test.rule", "summary": "Test", "safety": "safe", "rootPath": "~/Library/Caches/plugin", "pattern": "**"}]
        """
        store.addFileData("/Users/test/rules.d/plugin.json", Data(json.utf8))
        let loaded = PluginRuleLoader.load(
            bundledDirectory: nil, pluginDirectories: [plugins], fileSystem: store, homeDirectory: Self.home
        )
        XCTAssertEqual(loaded.ruleSet.all.map(\.id), ["test.rule"], "\(loaded.errors)")

        let selection = AutoCleanPolicy().select([item("/Users/test/Library/Caches/plugin/a")], rules: loaded.ruleSet)

        XCTAssertEqual(selection.toClean, [])
    }
}
