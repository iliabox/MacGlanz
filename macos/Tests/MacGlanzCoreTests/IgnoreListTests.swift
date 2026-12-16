// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// REQ-SAF-03: the ignore list covers paths, rule ids and categories.
final class IgnoreListTests: XCTestCase {
    private func item(_ path: String, rule: String? = "test.rule", category: ScanCategory = .systemJunk) -> ScanItem {
        ScanItem(path: URL(filePath: path), size: 1, category: category, ruleID: rule)
    }

    func testIgnoresPathsAndEverythingBelowThem() {
        let list = IgnoreList(paths: [URL(filePath: "/Users/test/Library/Caches/keep")])
        XCTAssertTrue(list.isIgnored(item("/Users/test/Library/Caches/keep")))
        XCTAssertTrue(list.isIgnored(item("/Users/test/Library/Caches/keep/inner/file")))
        XCTAssertFalse(list.isIgnored(item("/Users/test/Library/Caches/keeper")))
    }

    func testIgnoresRuleIDsAndCategories() {
        let list = IgnoreList(ruleIDs: ["xcode.archives"], categories: [.browserData])
        XCTAssertTrue(list.isIgnored(item("/a", rule: "xcode.archives")))
        XCTAssertTrue(list.isIgnored(item("/b", category: .browserData)))
        XCTAssertFalse(list.isIgnored(item("/c", rule: "xcode.derived-data")))
    }

    func testFindsIgnoredPathsInsideAFolder() {
        let list = IgnoreList(paths: [URL(filePath: "/Users/test/Library/Caches/app/keep")])
        XCTAssertTrue(list.containsIgnoredPath(within: URL(filePath: "/Users/test/Library/Caches/app")))
        XCTAssertFalse(list.containsIgnoredPath(within: URL(filePath: "/Users/test/Library/Caches/other")))
    }

    func testRoundTripsThroughJSON() throws {
        let list = IgnoreList(paths: [URL(filePath: "/x")], ruleIDs: ["a.b"], categories: [.trash])
        let decoded = try JSONDecoder().decode(IgnoreList.self, from: JSONEncoder().encode(list))
        XCTAssertEqual(decoded, list)
        XCTAssertEqual(decoded.version, IgnoreList.currentVersion)
    }

    func testPathsCanBeAddedAndRemovedOnce() {
        let list = IgnoreList(ruleIDs: ["a.b"])
            .adding(path: URL(filePath: "/Users/test/Movies/keep.mov"))
            .adding(path: URL(filePath: "/Users/test/Movies/keep.mov/"))

        XCTAssertEqual(list.paths, ["/Users/test/Movies/keep.mov"], "the same path is stored once")
        XCTAssertEqual(list.ruleIDs, ["a.b"])
        XCTAssertTrue(list.removing(path: "/Users/test/Movies/keep.mov").paths.isEmpty)
    }

    func testAnIgnoreListProvidesItself() {
        let list = IgnoreList(paths: [URL(filePath: "/Users/test/a")])
        let provider: any IgnoreListProviding = list

        XCTAssertEqual(provider.current, list)
    }
}
