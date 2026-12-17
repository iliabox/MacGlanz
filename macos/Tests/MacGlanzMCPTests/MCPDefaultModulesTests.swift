// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// SPEC-016 REQ-MCP-05: what an agent gets when it names no modules.
final class MCPDefaultModulesTests: XCTestCase {
    private let cache = "/Users/test/Library/Caches/test/a"
    private let movie = "/Users/test/Movies/wedding.mov"

    func testAPlanWithoutModulesLeavesThePersonsOwnFilesOut() async throws {
        let harness = MCPTestHarness(items: [MCPTestHarness.item(cache)], personal: [MCPTestHarness.item(movie, ruleID: nil)])

        let plan = harness.toolJSON(await harness.callTool("plan_clean"))
        XCTAssertEqual(plan?["items"]?.arrayValue?.compactMap { $0["path"]?.stringValue }, [cache])

        let named = harness.toolJSON(await harness.callTool("plan_clean", ["modules": ["everything"]], id: 2))
        XCTAssertEqual(named?["items"]?.arrayValue?.count, 2, "an agent that names the module still gets them")
    }

    func testAScanWithoutModulesStillReportsEverything() async throws {
        let harness = MCPTestHarness(items: [MCPTestHarness.item(cache)], personal: [MCPTestHarness.item(movie, ruleID: nil)])

        let report = harness.toolJSON(await harness.callTool("scan"))

        XCTAssertEqual(report?["items"]?.arrayValue?.count, 2)
    }

    func testAPlanLeavesOutFilesThatWouldBeSkipped() async throws {
        let inUse = MCPTestHarness.item("/Users/test/Library/Caches/test/open", size: 5_000, skipReason: .inUse)
        let harness = MCPTestHarness(items: [MCPTestHarness.item(cache), inUse])

        let plan = harness.toolJSON(await harness.callTool("plan_clean"))

        XCTAssertEqual(plan?["items"]?.arrayValue?.compactMap { $0["path"]?.stringValue }, [cache])
        XCTAssertEqual(plan?["totalBytes"]?.intValue, 1_000)
        let request = try XCTUnwrap(harness.approvals.pending())
        XCTAssertEqual(request.itemCount, 1, "the card counts only what will be moved")
        XCTAssertEqual(request.totalBytes, 1_000)
    }
}
