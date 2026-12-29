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

    func testCaseDoesNotMatter() {
        let list = IgnoreList(paths: [URL(filePath: "/Users/test/Library/Caches/App/Keep")])
        XCTAssertTrue(list.isIgnored(path: URL(filePath: "/users/test/library/caches/app/keep/file")))
        XCTAssertTrue(list.containsIgnoredPath(within: URL(filePath: "/Users/test/library/caches/app")))
    }

    func testMovingAFolderWithAnIgnoredPathInsideIsForbidden() {
        let list = IgnoreList(paths: [URL(filePath: "/Users/test/Library/Caches/app/keep")], ruleIDs: ["keep.rule"])
        for path in ["app", "app/keep", "app/keep/file", "APP"] {
            XCTAssertTrue(list.forbidsMoving(item("/Users/test/Library/Caches/" + path)), path)
        }
        XCTAssertTrue(list.forbidsMoving(item("/other", rule: "keep.rule")))
        for path in ["app/keeper", "app/other", "application"] {
            XCTAssertFalse(list.forbidsMoving(item("/Users/test/Library/Caches/" + path)), path)
        }
        XCTAssertFalse(IgnoreList().forbidsMoving(item("/Users/test/Library/Caches/app")))
    }

    /// Uses a real link in a temporary folder: the list names the real place, the item the link.
    func testALinkToAnIgnoredPlaceDoesNotGetAround() throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appending(component: UUID().uuidString, directoryHint: .isDirectory)
        let real = folder.appending(component: "real", directoryHint: .isDirectory)
        let link = folder.appending(component: "link", directoryHint: .notDirectory)
        try files.createDirectory(at: real.appending(component: "keep"), withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        try files.createSymbolicLink(at: link, withDestinationURL: real)
        let list = IgnoreList(paths: [real.appending(component: "keep")])

        XCTAssertTrue(list.forbidsMoving(item(PathMath.path(of: link) + "/keep")))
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

    func testAMagicPrefixDoesNotGetAroundTheList() {
        let plain = IgnoreList(paths: [URL(filePath: "/Users/test/keep")])
        let spelled = IgnoreList(paths: [URL(filePath: "/.nofollow/Users/test/keep")])

        for list in [plain, spelled] {
            for prefix in ["", "/.nofollow", "/.resolve/1"] {
                let file = URL(filePath: prefix + "/Users/test/keep/file")
                let item = ScanItem(path: file, size: 1, category: .systemJunk, ruleID: "x")
                let folder = URL(filePath: prefix + "/Users/test")
                XCTAssertTrue(list.isIgnored(path: file), file.path())
                XCTAssertTrue(list.isIgnored(standardizedPath: prefix + "/Users/test/keep"), prefix)
                XCTAssertTrue(list.isIgnoredResolving(path: file), file.path())
                XCTAssertTrue(list.forbidsMoving(item), file.path())
                XCTAssertTrue(list.containsIgnoredPath(within: folder), folder.path())
                XCTAssertFalse(list.isIgnored(path: URL(filePath: prefix + "/Users/test/other")), prefix)
            }
        }
    }
}
