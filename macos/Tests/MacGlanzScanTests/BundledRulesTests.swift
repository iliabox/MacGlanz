// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import MacGlanzSystem
import XCTest

/// REQ-RUL-04 / REQ-JNK-02: the repository's rules load, and the app ships an exact copy.
final class BundledRulesTests: XCTestCase {
    /// `<repo>/rules`, found from this file's location.
    private var repositoryRules: URL {
        URL(filePath: #filePath)
            .deletingLastPathComponent() // MacGlanzScanTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // macos
            .deletingLastPathComponent() // repository root
            .appending(component: "rules", directoryHint: .isDirectory)
    }

    func testRepositoryRulesLoadWithoutErrors() throws {
        let rules = try RuleSet.load(
            directory: repositoryRules, fileSystem: FileManagerFileSystem(), homeDirectory: URL(filePath: "/Users/test")
        )
        XCTAssertFalse(rules.all.isEmpty)
    }

    func testBundledRulesAreAnExactCopyOfTheRepositoryRules() throws {
        let bundled = try XCTUnwrap(BundledRules.directory)
        let names = { (folder: URL) in
            try FileManagerFileSystem().contentsOfDirectory(at: folder)
                .map { $0.lastPathComponent }
                .filter { $0.hasSuffix(".json") }
                .sorted()
        }
        XCTAssertEqual(try names(bundled), try names(repositoryRules), "copy rules/*.json into Sources/MacGlanzScan/Resources/rules")
        for name in try names(repositoryRules) {
            let original = try Data(contentsOf: repositoryRules.appending(component: name))
            let copy = try Data(contentsOf: bundled.appending(component: name))
            XCTAssertEqual(copy, original, "\(name) differs from rules/\(name)")
        }
    }

    func testBundledRulesLoad() throws {
        let rules = try BundledRules.load(fileSystem: FileManagerFileSystem(), homeDirectory: URL(filePath: "/Users/test"))
        XCTAssertEqual(Set(rules.all.map(\.source)), ["browsers", "system", "tmp", "xcode"])
    }

    /// SPEC-021 REQ-TMP-01: the three tmp rules load with unique ids and caution safety.
    func testTmpRulesLoadWithUniqueIDsAndCautionSafety() throws {
        let rules = try BundledRules.load(fileSystem: FileManagerFileSystem(), homeDirectory: URL(filePath: "/Users/test"))
        let tmp = rules.tmpRules()
        XCTAssertEqual(tmp.all.map(\.id).sorted(), ["tmp.private-tmp", "tmp.var-folders", "tmp.var-tmp"])
        XCTAssertTrue(tmp.all.allSatisfy { $0.safety == .caution })
        XCTAssertEqual(rules.all.count, rules.excludingTmpRules().all.count + tmp.all.count)
    }
}
