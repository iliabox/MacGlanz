// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// SPEC-013 REQ-AUT-04 and §7: an automatic clean may take only items found by `safe` rules, up
/// to a cap per run; `caution` and `neverAuto` items and items without a rule are only reported.
/// Pure selection; nothing is moved here.
final class AutoCleanPolicyTests: XCTestCase {
    private static let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)
    private static let gigabyte: Int64 = 1_073_741_824

    private func rules() throws -> RuleSet {
        RuleSet(rules: [
            try PathRule(id: "xcode.derived-data", summary: "Xcode build products", safety: .safe,
                         rootPath: "~/Library/Developer/Xcode/DerivedData", pattern: "**", homeDirectory: Self.home),
            try PathRule(id: "logs.user", summary: "Old logs", safety: .caution,
                         rootPath: "~/Library/Logs", pattern: "**", homeDirectory: Self.home),
            try PathRule(id: "mail.downloads", summary: "Mail downloads", safety: .neverAuto,
                         rootPath: "~/Library/Containers/com.example.mail/Downloads", pattern: "**", homeDirectory: Self.home)
        ])
    }

    private func item(_ path: String, _ gigabytes: Int64, rule: String?) -> ScanItem {
        ScanItem(
            path: URL(filePath: path), size: gigabytes * Self.gigabyte, category: .systemJunk, ruleID: rule,
            fileID: FileIdentity(device: 1, inode: 1)
        )
    }

    func testOnlySafeRulesAreCleanedAutomatically() throws {
        let safe = item("/Users/test/Library/Developer/Xcode/DerivedData/A", 5, rule: "xcode.derived-data")
        let caution = item("/Users/test/Library/Logs/big.log", 8, rule: "logs.user")
        let never = item("/Users/test/Library/Containers/com.example.mail/Downloads/x", 1, rule: "mail.downloads")
        let unknown = item("/Users/test/Library/Caches/x", 1, rule: nil)

        let selection = AutoCleanPolicy(capBytes: 10 * Self.gigabyte).select([safe, caution, never, unknown], rules: try rules())

        XCTAssertEqual(selection.toClean, [safe])
        XCTAssertEqual(Set(selection.reportedOnly), [caution, never, unknown])
        XCTAssertFalse(selection.reachedCap)
    }

    /// The cap is never passed, but one item that does not fit does not keep the smaller ones after it.
    func testAnItemThatDoesNotFitIsSkippedAndTheNextOnesStillCount() throws {
        let first = item("/Users/test/Library/Developer/Xcode/DerivedData/A", 6, rule: "xcode.derived-data")
        let second = item("/Users/test/Library/Developer/Xcode/DerivedData/B", 6, rule: "xcode.derived-data")
        let third = item("/Users/test/Library/Developer/Xcode/DerivedData/C", 4, rule: "xcode.derived-data")
        let fourth = item("/Users/test/Library/Developer/Xcode/DerivedData/D", 1, rule: "xcode.derived-data")

        let selection = AutoCleanPolicy(capBytes: 10 * Self.gigabyte).select([first, second, third, fourth], rules: try rules())

        XCTAssertEqual(selection.toClean, [first, third])
        XCTAssertEqual(selection.reportedOnly, [second, fourth])
        XCTAssertTrue(selection.reachedCap)
    }

    /// SPEC-021 §7: tmp rule ids are never auto-cleaned, even if a rule file marks them safe.
    func testTmpRulesAreNeverCleanedAutomatically() throws {
        var rules = try rules()
        rules = RuleSet(rules: rules.all + [try PathRule(
            id: "tmp.private-tmp", summary: "Temporary files", safety: .safe,
            rootPath: "/private/tmp", pattern: "**", homeDirectory: Self.home
        )])
        let tmp = item("/tmp/lock", 5, rule: "tmp.private-tmp")

        let selection = AutoCleanPolicy().select([tmp], rules: rules)

        XCTAssertTrue(selection.toClean.isEmpty)
        XCTAssertEqual(selection.reportedOnly, [tmp])
    }

    func testTheDefaultCapIsTenGigabytes() {
        XCTAssertEqual(AutoCleanPolicy.defaultCapBytes, 10 * Self.gigabyte)
    }

    /// SPEC-022 REQ-SEC-01: a rule id the report carries is worth nothing unless the rules map the
    /// item's current path to the same id.
    func testRuleIDMustMatchPath() throws {
        let elsewhere = item("/Users/test/Documents/work", 1, rule: "xcode.derived-data")
        let real = item("/Users/test/Library/Developer/Xcode/DerivedData/A", 1, rule: "xcode.derived-data")
        let swapped = item("/Users/test/Library/Developer/Xcode/DerivedData/B", 1, rule: "logs.user")

        let selection = AutoCleanPolicy().select([elsewhere, real, swapped], rules: try rules())

        XCTAssertEqual(selection.toClean, [real])
        XCTAssertEqual(Set(selection.reportedOnly), [elsewhere, swapped])
    }

    /// SPEC-022 REQ-SEC-03: an item that cannot be proven unchanged is never taken by a policy.
    func testItemWithoutIdentityIsReportedOnly() throws {
        let unproven = ScanItem(
            path: URL(filePath: "/Users/test/Library/Developer/Xcode/DerivedData/A"), size: 1, category: .systemJunk,
            ruleID: "xcode.derived-data"
        )

        let selection = AutoCleanPolicy().select([unproven], rules: try rules())

        XCTAssertTrue(selection.toClean.isEmpty)
        XCTAssertEqual(selection.reportedOnly, [unproven])
    }

    /// SPEC-022 REQ-SEC-06: the cap counts what the item measures now, not what the plan said.
    func testRemeasuresBeforeCap() throws {
        let grew = item("/Users/test/Library/Developer/Xcode/DerivedData/A", 1, rule: "xcode.derived-data")
        let small = item("/Users/test/Library/Developer/Xcode/DerivedData/B", 1, rule: "xcode.derived-data")
        let measure: (ScanItem) -> (bytes: Int64, complete: Bool) = { scanned in
            (scanned == grew ? 20 * Self.gigabyte : Self.gigabyte, true)
        }

        let selection = AutoCleanPolicy(capBytes: 10 * Self.gigabyte).select([grew, small], rules: try rules(), measure: measure)

        XCTAssertEqual(selection.toClean, [small], "the grown item no longer fits; the next one does")
        XCTAssertEqual(selection.reportedOnly, [grew])
        XCTAssertTrue(selection.reachedCap)
    }

    /// Without a fresh measurement the cap counts what an item takes, not only what it frees.
    func testTheCapCountsSharedSpaceToo() throws {
        let shared = ScanItem(
            path: URL(filePath: "/Users/test/Library/Developer/Xcode/DerivedData/A"), size: 0, category: .systemJunk,
            ruleID: "xcode.derived-data", fileID: FileIdentity(device: 1, inode: 1), diskSize: 20 * Self.gigabyte
        )

        let selection = AutoCleanPolicy(capBytes: 10 * Self.gigabyte).select([shared], rules: try rules())

        XCTAssertEqual(selection.overCap, [shared])
    }

    func testIncompleteSizeIsNotAutoCleaned() throws {
        let unknown = item("/Users/test/Library/Developer/Xcode/DerivedData/A", 1, rule: "xcode.derived-data")
        let known = item("/Users/test/Library/Developer/Xcode/DerivedData/B", 1, rule: "xcode.derived-data")

        let selection = AutoCleanPolicy().select([unknown, known], rules: try rules(), measure: { scanned in
            (Self.gigabyte, scanned != unknown)
        })

        XCTAssertEqual(selection.toClean, [known])
        XCTAssertEqual(selection.reportedOnly, [unknown])
    }
}
