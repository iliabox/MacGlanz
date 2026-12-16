// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// REQ-RUL-02/03: rule fields and glob semantics.
final class PathRuleTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    private func rule(_ pattern: String, root: String = "/tmp/x", id: String = "test.rule") throws -> PathRule {
        try PathRule(id: id, summary: "Test", safety: .safe, rootPath: root, pattern: pattern, homeDirectory: home)
    }

    private func url(_ path: String) -> URL { URL(filePath: path) }

    func testSingleStarStaysInOneFolder() throws {
        let logs = try rule("*.log")
        XCTAssertTrue(logs.matches(url("/tmp/x/a.log")))
        XCTAssertFalse(logs.matches(url("/tmp/x/sub/a.log")))
        XCTAssertFalse(logs.matches(url("/tmp/x/a.txt")))
    }

    func testDoubleStarCrossesFolders() throws {
        let app = try rule("com.example.app/**")
        XCTAssertTrue(app.matches(url("/tmp/x/com.example.app/blob")))
        XCTAssertTrue(app.matches(url("/tmp/x/com.example.app/deep/er/blob")))
        XCTAssertFalse(app.matches(url("/tmp/x/com.example.other/blob")))
        let anyLog = try rule("**/*.log")
        XCTAssertTrue(anyLog.matches(url("/tmp/x/a.log")))
        XCTAssertTrue(anyLog.matches(url("/tmp/x/a/b/c.log")))
    }

    func testQuestionMarkMatchesOneCharacterButNotASlash() throws {
        let numbered = try rule("log?.txt")
        XCTAssertTrue(numbered.matches(url("/tmp/x/log1.txt")))
        XCTAssertFalse(numbered.matches(url("/tmp/x/log12.txt")))
        XCTAssertFalse(try rule("a?b").matches(url("/tmp/x/a/b")))
    }

    func testRegexMetacharactersAreLiteral() throws {
        let odd = try rule("a+b(c)[1].log")
        XCTAssertTrue(odd.matches(url("/tmp/x/a+b(c)[1].log")))
        XCTAssertFalse(odd.matches(url("/tmp/x/aab(c)[1].log")))
    }

    func testMatchesOnlyBelowTheRootAndNeverTheRootItself() throws {
        let all = try rule("**")
        XCTAssertFalse(all.matches(url("/tmp/x")))
        XCTAssertFalse(all.matches(url("/tmp/xy/file")))
        XCTAssertFalse(all.matches(url("/tmp/other/file")))
        XCTAssertTrue(all.matches(url("/tmp/x/file")))
    }

    func testTildeExpandsToTheHomeFolder() throws {
        let caches = try rule("**", root: "~/Library/Caches/Firefox")
        XCTAssertEqual(PathMath.path(of: caches.root), "/Users/test/Library/Caches/Firefox")
        XCTAssertTrue(caches.matches(url("/Users/test/Library/Caches/Firefox/blob")))
    }

    func testWholeFolderMatching() throws {
        XCTAssertTrue(try rule("**").matchesSubtree(url("/tmp/x/any")))
        XCTAssertTrue(try rule("com.example.app/**").matchesSubtree(url("/tmp/x/com.example.app")))
        XCTAssertFalse(try rule("com.example.app/**").matchesSubtree(url("/tmp/x/other")))
        XCTAssertFalse(try rule("*.log").matchesSubtree(url("/tmp/x/sub")))
        XCTAssertFalse(try rule("**").matchesSubtree(url("/tmp/x")))
    }

    func testInvalidFieldsThrow() {
        XCTAssertThrowsError(try rule("**", id: "nodot"))
        XCTAssertThrowsError(try rule("**", id: "Upper.case"))
        XCTAssertThrowsError(try rule("**", root: "relative/path"))
        XCTAssertThrowsError(try rule("**", root: "/"))
        XCTAssertThrowsError(try rule("/absolute"))
        XCTAssertThrowsError(try rule("../escape"))
        XCTAssertThrowsError(try rule(""))
        XCTAssertThrowsError(try PathRule(
            id: "a.b", summary: " ", safety: .safe, rootPath: "/tmp/x", pattern: "**", homeDirectory: home
        ))
    }

    func testRootsInProtectedLocationsAreRejected() {
        XCTAssertThrowsError(try rule("**", root: "/System/Library/Caches")) { error in
            XCTAssertEqual(error as? RuleError, .invalidRule(id: "test.rule", reason: "rootPath is a protected location"))
        }
        XCTAssertThrowsError(try rule("**", root: "~"))
        XCTAssertThrowsError(try rule("**", root: "/Applications"))
        XCTAssertThrowsError(try rule("**", root: "~/Documents"))
    }

    /// SPEC-021: the tmp areas under /private are protected as a whole but may be rule roots;
    /// the root itself is never a scan item and the Cleaner re-checks every path.
    func testPrivateTmpAreasCanBeRuleRoots() throws {
        XCTAssertNoThrow(try rule("**", root: "/private/tmp"))
        XCTAssertNoThrow(try rule("**", root: "/private/var/tmp"))
        XCTAssertNoThrow(try rule("**", root: "/private/var/folders"))
    }
}
