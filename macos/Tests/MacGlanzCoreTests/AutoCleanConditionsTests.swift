// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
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
}
