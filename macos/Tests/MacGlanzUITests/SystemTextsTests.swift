// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
@testable import MacGlanzUI
import XCTest

/// Texts that reach the screen from data have a translation (REQ-UI-12).
final class SystemTextsTests: XCTestCase {
    func testEveryBundledRuleHasATranslatedSummary() throws {
        var root = URL(filePath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        let files = try FileManager.default
            .contentsOfDirectory(at: root.appending(path: "rules"), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        let rules = try files.flatMap { file in
            try RuleSet(json: Data(contentsOf: file), source: "", homeDirectory: URL(filePath: "/Users/test")).all
        }
        XCTAssertFalse(rules.isEmpty)
        for rule in rules {
            XCTAssertNotNil(SystemTexts.translatedRuleSummary(rule.summary), rule.id)
        }
    }

    func testAPluginSummaryStaysAsWritten() {
        XCTAssertEqual(SystemTexts.ruleSummary("Gradle daemon logs"), "Gradle daemon logs")
    }

    func testSmartVerdicts() {
        XCTAssertEqual(["Verified", "Failing", "Unknown"].map(SystemTexts.smartVerdict), ["Verified", "Failing", "Unknown"])
    }
}
