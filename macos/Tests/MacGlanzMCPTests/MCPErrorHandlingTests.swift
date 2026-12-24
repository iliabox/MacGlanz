// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzMCP
import XCTest

/// MCP error mapping (REQ-MCP-10): a tool's unexpected error becomes an internalError reply, and
/// a `clean` that would move more items than the server allows is refused (REQ-MCP-12).
final class MCPErrorHandlingTests: XCTestCase {
    func testCleanRefusesMoreItemsThanTheServerAllows() async throws {
        let items = [MCPTestHarness.item("/Users/test/Library/Caches/test/a"), MCPTestHarness.item("/Users/test/Library/Caches/test/b")]
        let harness = MCPTestHarness(items: items, maxItemsPerClean: 1)
        // Inject a pending clean plan directly (plan_clean itself would refuse this many items).
        let issued = harness.confirmations.issue(kind: .clean, actionHash: ConfirmationService.planHash(of: items), items: items)
        // With nothing on the screen there is nothing to approve, so a policy lets the plan through.
        let policy = AgentPolicy(label: "nightly", capBytes: 10_000)
        harness.allow(policy)

        let reply = await harness.callTool("clean", ["confirmToken": .string(issued.token), "policyId": .string(policy.id.uuidString)])

        XCTAssertTrue((reply["error"]?.objectValue?["message"]?.stringValue ?? "").contains("TOO_MANY_ITEMS"))
        XCTAssertTrue(harness.trash.calls.moved.isEmpty)
    }

    func testAnUnexpectedToolErrorBecomesAnInternalErrorReply() async {
        let harness = MCPTestHarness(items: [], rulesError: URLError(.cannotConnectToHost))

        let reply = await harness.callTool("rules")

        XCTAssertEqual(reply["error"]?.objectValue?["code"]?.intValue, Int64(JSONRPC.internalError))
    }
}
