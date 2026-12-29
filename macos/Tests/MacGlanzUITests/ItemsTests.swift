// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI
import XCTest
@testable import MacGlanzUI

/// The list models of the screens (SPEC-004/005/007): category grouping, the Large Files filter
/// and the app footprint shown on the Applications screen.
final class ItemsTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    private func rule(_ id: String, source: String, root: String = "/tmp") throws -> PathRule {
        try PathRule(
            id: id, summary: id, safety: .safe, rootPath: root, pattern: "**",
            source: source, homeDirectory: home
        )
    }

    // MARK: - Junk categories

    func testCategoriesFollowTheFixedOrderWhateverTheRuleOrder() throws {
        let rules = RuleSet(rules: [
            try rule("tmp.a", source: "tmp"),
            try rule("browsers.a", source: "browsers"),
            try rule("system.a", source: "system"),
            try rule("xcode.a", source: "xcode")
        ])

        XCTAssertEqual(JunkCategory.categories(for: rules).map(\.id), ["xcode", "system", "browsers", "tmp"])
    }

    func testBrowserCachesStartUncheckedAndOthersChecked() throws {
        let rules = RuleSet(rules: [
            try rule("xcode.a", source: "xcode"),
            try rule("browsers.a", source: "browsers")
        ])

        let categories = JunkCategory.categories(for: rules)

        XCTAssertEqual(categories.first { $0.id == "browsers" }?.selectedByDefault, false)
        XCTAssertEqual(categories.first { $0.id == "xcode" }?.selectedByDefault, true)
    }

    /// Downloading packages again needs the network and time, so the person ticks them.
    func testPackageCachesStartUnchecked() throws {
        let rules = RuleSet(rules: [try rule("packages.a", source: "packages")])

        let category = try XCTUnwrap(JunkCategory.categories(for: rules).first)

        XCTAssertEqual(category.title, "Package Caches")
        XCTAssertFalse(category.selectedByDefault)
    }

    func testEachCategoryOwnsTheRulesOfItsSource() throws {
        let rules = RuleSet(rules: [
            try rule("xcode.one", source: "xcode"),
            try rule("xcode.two", source: "xcode"),
            try rule("system.one", source: "system")
        ])

        let categories = JunkCategory.categories(for: rules)

        XCTAssertEqual(categories.first { $0.id == "xcode" }?.ruleIDs, ["xcode.one", "xcode.two"])
        XCTAssertEqual(categories.first { $0.id == "system" }?.ruleIDs, ["system.one"])
    }

    func testAnUnknownSourceBecomesOtherJunkWithItsRuleNames() throws {
        let rules = RuleSet(rules: [try rule("plugin.b", source: "plugin"), try rule("plugin.a", source: "plugin")])

        let other = try XCTUnwrap(JunkCategory.categories(for: rules).first)

        XCTAssertEqual(other.id, "plugin")
        XCTAssertEqual(other.title, "Other Junk")
        XCTAssertEqual(other.detail, "plugin.a, plugin.b")
    }

    func testWithSizeKeepsEverythingButTheSize() throws {
        let rules = RuleSet(rules: [try rule("xcode.a", source: "xcode")])
        let category = try XCTUnwrap(JunkCategory.categories(for: rules).first)

        let resized = category.withSize(42)

        XCTAssertEqual(resized.size, 42)
        XCTAssertEqual(resized.id, category.id)
        XCTAssertEqual(resized.ruleIDs, category.ruleIDs)
        XCTAssertEqual(resized.selectedByDefault, category.selectedByDefault)
    }

    // MARK: - Large Files filter

    private func file(size: Int64, old: Bool) -> LargeFile {
        LargeFile(
            id: "f", name: "f", location: "~", kind: "Video", symbol: "film",
            modifiedAt: Date(timeIntervalSince1970: 0), size: size, isOld: old
        )
    }

    func testTheLargeFiltersMatchTheirNames() {
        XCTAssertTrue(FileFilter.all.includes(file(size: 1, old: false)))
        XCTAssertTrue(FileFilter.large.includes(file(size: .gigabyte, old: false)))
        XCTAssertFalse(FileFilter.large.includes(file(size: .gigabyte - 1, old: false)))
        XCTAssertTrue(FileFilter.old.includes(file(size: 1, old: true)))
        XCTAssertFalse(FileFilter.old.includes(file(size: 1, old: false)))
    }

    func testEveryFilterHasATitleAndAnID() {
        for filter in FileFilter.allCases {
            XCTAssertEqual(filter.id, filter.rawValue)
            XCTAssertFalse(filter.title.isEmpty)
        }
    }

    // MARK: - Applications

    func testAnAppFootprintAddsUpToItsSize() {
        let app = InstalledApp(
            id: "a", name: "Alpha", version: "1.0", size: 1_000, lastUsed: nil, isUnused: true, tint: .blue
        )

        XCTAssertEqual(app.initial, "A")
        XCTAssertEqual(app.components.map(\.title), app.components.map(\.id), "the title identifies a component")
        XCTAssertEqual(app.components.map(\.size).reduce(0, +), 1_000)
    }
}
