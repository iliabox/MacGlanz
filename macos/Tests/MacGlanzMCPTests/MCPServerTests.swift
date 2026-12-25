// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import MacGlanzMCP
import MacGlanzScan
import TestingUtilities
import XCTest

/// SPEC-016 §9: the MCP server over an in-memory transport, with spy Trash and audit.
final class MCPServerTests: XCTestCase {
    // MARK: Handshake and catalog (REQ-MCP-01)

    func testInitializeHandshakeAndToolListing() async {
        let harness = MCPTestHarness(items: [])
        let initReply = await harness.call("{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{}}")
        let result = initReply["result"]?.objectValue
        XCTAssertEqual(result?["protocolVersion"]?.stringValue, MCPServer.protocolVersion)
        XCTAssertNotNil(result?["capabilities"])
        XCTAssertNotNil(result?["serverInfo"]?["name"])

        let toolsReply = await harness.call("{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/list\"}")
        let tools = toolsReply["result"]?["tools"]?.arrayValue
        let names = tools?.compactMap { $0["name"]?.stringValue }
        XCTAssertEqual(names, ["scan", "health", "duplicates", "apps", "leftovers", "rules", "history", "plan_clean", "clean", "undo"])
    }

    /// SPEC-024 SOL-T05: what `tools/list` names, `tools/call` knows.
    func testEveryListedToolAnswersACall() async {
        let harness = MCPTestHarness(items: [])
        for tool in MCPServer.toolCatalog {
            guard case .string(let name)? = tool["name"] else { return XCTFail("a tool without a name") }
            let reply = await harness.callTool(name)
            XCTAssertNotEqual(reply["error"]?["code"], .int(Int64(JSONRPC.methodNotFound)), name)
            XCTAssertFalse("\(reply)".contains("UNKNOWN_TOOL"), name)
        }
    }

    func testNotificationsGetNoReply() async {
        let harness = MCPTestHarness(items: [])
        let reply = try? await harness.server.handle(Data("{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}".utf8))
        XCTAssertNil(reply)
    }

    // MARK: plan_clean → clean (REQ-MCP-04/05/06)

    func testPlanCleanThenCleanWithHumanCode() async throws {
        let items = [
            MCPTestHarness.item("/Users/test/Library/Caches/test/a"),
            MCPTestHarness.item("/Users/test/Library/Caches/test/b", size: 2000)
        ]
        let harness = MCPTestHarness(items: items)

        let plan = harness.toolJSON(await harness.callTool("plan_clean", ["modules": ["stub"]]))
        let token = plan?["confirmToken"]?.stringValue
        XCTAssertNotNil(token)
        XCTAssertEqual(plan?["items"]?.arrayValue?.count, 2)
        // The human code went to the user's screen (the bridge), not into the agent channel.
        let request = try XCTUnwrap(harness.approvals.pending())
        XCTAssertEqual(request.action, .clean)
        XCTAssertTrue(request.code.hasPrefix("GLZ-"))
        XCTAssertNil(plan?["humanCode"])

        harness.approve(request.code)
        let cleanResult = await harness.callTool("clean", ["confirmToken": .string(token ?? ""), "humanCode": .string(request.code)])
        let operation = try XCTUnwrap(harness.toolJSON(cleanResult))
        XCTAssertEqual(operation["results"]?.arrayValue?.count, 2)
        XCTAssertEqual(harness.trash.calls.moved.count, 2)
        // REQ-MCP-11: the tool calls are audited with actor "mcp".
        XCTAssertTrue(harness.audit.events.contains { $0.actor == .mcp && $0.type == .mcpToolCall && $0.details["tool"] == "clean" })
        XCTAssertTrue(harness.audit.events.contains { $0.actor == .mcp && $0.type == .cleanStarted })
        // The pending request is cleared once the action ran.
        XCTAssertNil(try harness.approvals.pending())
    }

    func testCleanWithWrongOrExpiredTokenChangesNothing() async throws {
        let harness = MCPTestHarness(items: [MCPTestHarness.item("/Users/test/Library/Caches/test/a")])
        let plan = harness.toolJSON(await harness.callTool("plan_clean", ["modules": ["stub"]]))
        let token = plan?["confirmToken"]?.stringValue ?? ""

        let wrongCode = await harness.callTool("clean", ["confirmToken": .string(token), "humanCode": "GLZ-ZZZZ"], id: 2)
        XCTAssertEqual(wrongCode["error"]?.objectValue?["code"]?.intValue, Int64(JSONRPC.serverError))
        XCTAssertTrue((wrongCode["error"]?.objectValue?["message"]?.stringValue ?? "").contains("CONFIRMATION_REQUIRED"))
        XCTAssertTrue(harness.trash.calls.moved.isEmpty)

        let wrongToken = await harness.callTool("clean", ["confirmToken": "nope", "humanCode": "GLZ-ZZZZ"], id: 3)
        XCTAssertTrue((wrongToken["error"]?.objectValue?["message"]?.stringValue ?? "").contains("CONFIRMATION_REQUIRED"))
        XCTAssertTrue(harness.trash.calls.moved.isEmpty)
    }

    func testExpiredTokenIsRejected() async throws {
        let clock = MockClock()
        let harness = MCPTestHarness(items: [MCPTestHarness.item("/Users/test/Library/Caches/test/a")], clock: clock)
        let plan = harness.toolJSON(await harness.callTool("plan_clean", ["modules": ["stub"]]))
        let token = plan?["confirmToken"]?.stringValue ?? ""
        let request = try XCTUnwrap(harness.approvals.pending())
        harness.approve(request.code)
        clock.advance(by: 11 * 60) // past the 10-minute TTL
        let reply = await harness.callTool("clean", ["confirmToken": .string(token), "humanCode": .string(request.code)], id: 2)
        XCTAssertTrue((reply["error"]?.objectValue?["message"]?.stringValue ?? "").contains("CONFIRMATION_REQUIRED"))
        XCTAssertTrue(harness.trash.calls.moved.isEmpty)
    }

    func testProtectedPathInPlanIsSkippedAndNeverMoved() async throws {
        let harness = MCPTestHarness(items: [MCPTestHarness.item("/System/Library/Caches/test/protected")])
        let plan = harness.toolJSON(await harness.callTool("plan_clean", ["modules": ["stub"]]))
        let token = plan?["confirmToken"]?.stringValue ?? ""
        let request = try XCTUnwrap(harness.approvals.pending())
        harness.approve(request.code)
        let cleanResult = harness.toolJSON(await harness.callTool("clean", [
            "confirmToken": .string(token), "humanCode": .string(request.code)
        ]))
        let results = try XCTUnwrap(cleanResult?["results"]?.arrayValue)
        XCTAssertEqual(results.first?["status"]?.stringValue, "skipped")
        XCTAssertEqual(results.first?["skipReason"]?.stringValue, "protectedPath")
        XCTAssertTrue(harness.trash.calls.moved.isEmpty)
    }

    // MARK: Policy automation (REQ-MCP-13)

    func testCleanWithPolicyIdNeedsNoHumanCodeAndRespectsCap() async throws {
        let items = [
            MCPTestHarness.item("/Users/test/Library/Caches/test/a", size: 600),
            MCPTestHarness.item("/Users/test/Library/Caches/test/b", size: 600)
        ]
        let harness = MCPTestHarness(items: items)
        let policy = AgentPolicy(label: "nightly", capBytes: 1000)
        harness.allow(policy)

        let plan = harness.toolJSON(await harness.callTool("plan_clean", ["modules": ["stub"]]))
        let token = plan?["confirmToken"]?.stringValue ?? ""
        let cleanResult = harness.toolJSON(await harness.callTool("clean", [
            "confirmToken": .string(token), "policyId": .string(policy.id.uuidString)
        ]))
        let results = try XCTUnwrap(cleanResult?["results"]?.arrayValue)
        // Cap 1000 bytes: the first 600-byte item fits, the second would pass the cap.
        XCTAssertEqual(results.filter { $0["status"]?.stringValue == "movedToTrash" }.count, 1)
        XCTAssertEqual(harness.trash.calls.moved.count, 1)
    }

    func testPolicyCleanSkipsWhatAProgramTookUpAfterTheFirstCheck() async throws {
        let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)
        let rules = RuleSet(rules: [
            try PathRule(
                id: "test.app", summary: "App", safety: .safe, rootPath: "~/Library/Caches/app", pattern: "**",
                source: "test", skipWhileRunning: ["com.example.app"], homeDirectory: home
            ),
            try PathRule(
                id: "test.tool", summary: "Tool", safety: .safe, rootPath: "~/Library/Caches/tool", pattern: "**",
                source: "test", skipWhileProcess: ["xcodebuild"], homeDirectory: home
            )
        ])
        let items = [
            MCPTestHarness.item("/Users/test/Library/Caches/app/a", ruleID: "test.app"),
            MCPTestHarness.item("/Users/test/Library/Caches/tool/a", ruleID: "test.tool")
        ]
        // The app opens, xcodebuild starts, nothing can be told any more.
        let cases: [(@Sendable (StubActivity) -> Void, skipped: [String])] = [
            ({ $0.run("com.example.app") }, [items[0].path.path]),
            ({ $0.run("xcodebuild") }, [items[1].path.path]),
            ({ $0.becomeUnknown() }, items.map(\.path.path))
        ]
        for (change, skipped) in cases {
            let activity = StubActivity()
            activity.change(after: 2, change)
            let harness = MCPTestHarness(items: items, rules: rules, activity: activity)
            let policy = AgentPolicy(label: "nightly", capBytes: 10_000)
            harness.allow(policy)
            let plan = harness.toolJSON(await harness.callTool("plan_clean", ["modules": ["stub"]]))

            let reply = harness.toolJSON(await harness.callTool("clean", [
                "confirmToken": .string(plan?["confirmToken"]?.stringValue ?? ""), "policyId": .string(policy.id.uuidString)
            ]))

            let results = try XCTUnwrap(reply?["results"]?.arrayValue).compactMap(\.objectValue)
            XCTAssertEqual(results.count, 2, "nothing is dropped silently: \(skipped)")
            XCTAssertEqual(results.filter { $0["skipReason"]?.stringValue == "inUse" }.count, skipped.count, "\(skipped)")
            XCTAssertEqual(
                Set(harness.trash.calls.moved.map(\.path)), Set(items.map(\.path.path)).subtracting(skipped), "\(skipped)"
            )
        }
    }

    func testRevokedPolicyApprovesNothing() async throws {
        let harness = MCPTestHarness(items: [MCPTestHarness.item("/Users/test/Library/Caches/test/a")])
        let policy = AgentPolicy(label: "old", capBytes: 10_000)
        harness.allow(policy)
        try harness.policies.revoke(id: policy.id, at: Date(timeIntervalSince1970: 1_800_000_000))
        let plan = harness.toolJSON(await harness.callTool("plan_clean", ["modules": ["stub"]]))
        let token = plan?["confirmToken"]?.stringValue ?? ""
        let reply = await harness.callTool("clean", ["confirmToken": .string(token), "policyId": .string(policy.id.uuidString)], id: 2)
        XCTAssertTrue((reply["error"]?.objectValue?["message"]?.stringValue ?? "").contains("CONFIRMATION_REQUIRED"))
        XCTAssertTrue(harness.trash.calls.moved.isEmpty)
    }

    // MARK: Undo (REQ-MCP-07)

    func testUndoRequiresConfirmationThenRestores() async throws {
        let harness = MCPTestHarness(items: [MCPTestHarness.item("/Users/test/Library/Caches/test/a")])
        let policy = AgentPolicy(label: "test", capBytes: 10_000)
        harness.allow(policy)
        let plan = harness.toolJSON(await harness.callTool("plan_clean", ["modules": ["stub"]]))
        let cleanResult = harness.toolJSON(await harness.callTool("clean", [
            "confirmToken": .string(plan?["confirmToken"]?.stringValue ?? ""), "policyId": .string(policy.id.uuidString)
        ]))
        let operationID = try XCTUnwrap(cleanResult?["id"]?.stringValue)

        // First undo call only asks: it returns a token and shows a code in the UI.
        let ask = harness.toolJSON(await harness.callTool("undo", ["operationID": .string(operationID)]))
        XCTAssertEqual(ask?["needsApproval"]?.boolValue, true)
        let undoToken = try XCTUnwrap(ask?["confirmToken"]?.stringValue)
        let request = try XCTUnwrap(harness.approvals.pending())
        XCTAssertEqual(request.action, .undo)

        harness.approve(request.code)
        let undone = await harness.callTool("undo", [
            "operationID": .string(operationID), "confirmToken": .string(undoToken), "humanCode": .string(request.code)
        ], id: 2)
        let results = try XCTUnwrap(harness.toolJSONList(undone))
        XCTAssertNotNil(results.first?["restoredURL"])
        XCTAssertEqual(harness.trash.calls.restored.count, 1)
        XCTAssertTrue(harness.audit.events.contains { $0.actor == .mcp && $0.type == .undo })
    }

    // MARK: Read-only tools and robustness (REQ-MCP-03/10)

    func testReadOnlyToolsRunWithoutApproval() async {
        let harness = MCPTestHarness(items: [MCPTestHarness.item("/Users/test/Library/Caches/test/a")])
        for tool in ["scan", "health", "duplicates", "apps", "rules", "history"] {
            let result = await harness.callTool(tool, tool == "scan" ? ["modules": ["stub"]] : [:])
            XCTAssertNil(result["error"], "tool \(tool) failed: \(result)")
            XCTAssertNotNil(result["content"])
        }
        XCTAssertTrue(harness.trash.calls.moved.isEmpty)
    }

    func testMalformedJSONIsAnErrorAndChangesNothing() async {
        let harness = MCPTestHarness(items: [MCPTestHarness.item("/Users/test/Library/Caches/test/a")])
        let reply = await harness.call("{\"jsonrpc\":\"2.0\",\"id\":99,\"method\":\"tools/call\",\"params\":{broken")
        XCTAssertEqual(reply["error"]?.objectValue?["code"]?.intValue, Int64(JSONRPC.parseError))
        XCTAssertEqual(reply["id"]?.intValue, 99)
        XCTAssertTrue(harness.trash.calls.moved.isEmpty)
        let noID = try? await harness.server.handle(Data("not json at all".utf8))
        XCTAssertNil(noID)
    }

    func testUnknownMethodAndToolAreErrors() async {
        let harness = MCPTestHarness(items: [])
        let reply = await harness.call("{\"jsonrpc\":\"2.0\",\"id\":5,\"method\":\"bogus\"}")
        XCTAssertEqual(reply["error"]?.objectValue?["code"]?.intValue, Int64(JSONRPC.methodNotFound))
        let tool = await harness.callTool("shred_everything")
        XCTAssertEqual(tool["error"]?.objectValue?["code"]?.intValue, Int64(JSONRPC.methodNotFound))
    }

    // MARK: Managed config (SPEC-022 REQ-SEC-07)

    func testMCPCleanHonoursManagedDryRun() async throws {
        let items = [MCPTestHarness.item("/Users/test/Library/Caches/test/a", size: 600)]
        let harness = MCPTestHarness(items: items, restrictions: CleanRestrictions(forceDryRun: true, autoCleanCap: nil))
        let plan = harness.toolJSON(await harness.callTool("plan_clean", ["modules": ["stub"]]))
        let token = plan?["confirmToken"]?.stringValue ?? ""
        let code = try XCTUnwrap(harness.approvals.pending()?.code)
        harness.approve(code)

        let result = await harness.callTool("clean", ["confirmToken": .string(token), "humanCode": .string(code)])

        let message = result["error"]?.objectValue?["message"]?.stringValue ?? ""
        XCTAssertTrue(message.contains("MANAGED_DRY_RUN"), message)
        XCTAssertTrue(harness.trash.calls.moved.isEmpty)
        XCTAssertNotNil(harness.confirmations.pending(for: token), "the token is not used up")
    }

    func testAlert5_ManagedCapAppliesToAPolicyClean() async throws {
        let items = [
            MCPTestHarness.item("/Users/test/Library/Caches/test/a", size: 600),
            MCPTestHarness.item("/Users/test/Library/Caches/test/b", size: 600)
        ]
        let harness = MCPTestHarness(items: items, restrictions: CleanRestrictions(forceDryRun: false, autoCleanCap: 0))
        let policy = AgentPolicy(label: "nightly", capBytes: 10_000)
        harness.allow(policy)
        let plan = harness.toolJSON(await harness.callTool("plan_clean", ["modules": ["stub"]]))

        _ = await harness.callTool("clean", [
            "confirmToken": .string(plan?["confirmToken"]?.stringValue ?? ""), "policyId": .string(policy.id.uuidString)
        ])

        XCTAssertTrue(harness.trash.calls.moved.isEmpty, "cap 0 moves nothing")
    }

    func testAlert11_ARootCannotMakeAnItemPolicyEligible() async throws {
        // A plan item whose rule id is "safe" but whose path no real-home rule covers.
        let outside = MCPTestHarness.item("/tmp/fake-home/Library/Caches/test/a", size: 600)
        let harness = MCPTestHarness(items: [outside])
        let policy = AgentPolicy(label: "nightly", capBytes: 10_000)
        harness.allow(policy)
        let plan = harness.toolJSON(await harness.callTool("plan_clean", ["modules": ["stub"]]))

        _ = await harness.callTool("clean", [
            "confirmToken": .string(plan?["confirmToken"]?.stringValue ?? ""), "policyId": .string(policy.id.uuidString)
        ])

        XCTAssertTrue(harness.trash.calls.moved.isEmpty)
    }
}
