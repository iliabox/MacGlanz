// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest

/// REQ-RUL-01/04/05/06: loading rule files and picking the matching rule.
final class RuleSetTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    private func ruleJSON(_ id: String, root: String = "/tmp/x", pattern: String = "**", safety: String = "safe") -> String {
        #"{"id":"\#(id)","summary":"S","safety":"\#(safety)","rootPath":"\#(root)","pattern":"\#(pattern)"}"#
    }

    private func load(_ json: String) throws -> RuleSet {
        try RuleSet(json: Data(json.utf8), source: "test", homeDirectory: home)
    }

    func testLoadsWrappedRules() throws {
        let set = try load(#"{"rules":[\#(ruleJSON("a.one"))]}"#)
        XCTAssertEqual(set.all.map(\.id), ["a.one"])
        XCTAssertEqual(set.all.first?.source, "test")
    }

    func testLoadsABareArray() throws {
        let set = try load("  [\(ruleJSON("a.one")), \(ruleJSON("a.two"))]")
        XCTAssertEqual(set.all.map(\.id), ["a.one", "a.two"])
    }

    func testInvalidJSONThrows() {
        XCTAssertThrowsError(try load("not json"))
        XCTAssertThrowsError(try load(#"{"rules":[{"id":"a.one"}]}"#))
        XCTAssertThrowsError(try load(#"{"rules":[\#(ruleJSON("a.one", safety: "maybe"))]}"#))
    }

    func testDuplicateIDsThrow() {
        XCTAssertThrowsError(try load("[\(ruleJSON("a.one")), \(ruleJSON("a.one"))]")) { error in
            XCTAssertEqual(error as? RuleError, .duplicateID("a.one"))
        }
    }

    func testRuleForReturnsTheFirstMatchingRule() throws {
        let set = try load("[\(ruleJSON("a.logs", pattern: "*.log")), \(ruleJSON("a.all"))]")
        XCTAssertEqual(set.rule(for: URL(filePath: "/tmp/x/a.log"))?.id, "a.logs")
        XCTAssertEqual(set.rule(for: URL(filePath: "/tmp/x/a.txt"))?.id, "a.all")
        XCTAssertNil(set.rule(for: URL(filePath: "/tmp/elsewhere/a.log")))
    }

    func testNeverAutoRulesNeedAnOptIn() throws {
        let set = try load("[\(ruleJSON("a.safe")), \(ruleJSON("a.risky", safety: "neverAuto"))]")
        XCTAssertEqual(set.smartScanRules().all.map(\.id), ["a.safe"])
        XCTAssertEqual(set.smartScanRules(optedIn: ["a.risky"]).all.map(\.id), ["a.safe", "a.risky"])
    }

    func testLoadsAFolderInFileNameOrderAndRejectsDuplicatesAcrossFiles() throws {
        let store = MockFileStore()
        let folder = URL(filePath: "/rules", directoryHint: .isDirectory)
        store.addFileData("/rules/b.json", Data("[\(ruleJSON("b.one"))]".utf8))
        store.addFileData("/rules/a.json", Data("[\(ruleJSON("a.one"))]".utf8))
        store.addFileData("/rules/notes.txt", Data("ignored".utf8))
        let set = try RuleSet.load(directory: folder, fileSystem: store, homeDirectory: home)
        XCTAssertEqual(set.all.map(\.id), ["a.one", "b.one"])
        XCTAssertEqual(set.all.map(\.source), ["a", "b"])

        store.addFileData("/rules/c.json", Data("[\(ruleJSON("a.one"))]".utf8))
        XCTAssertThrowsError(try RuleSet.load(directory: folder, fileSystem: store, homeDirectory: home))
    }
}
