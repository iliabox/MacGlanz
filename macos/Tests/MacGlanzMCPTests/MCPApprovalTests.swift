// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzMCP
import TestingUtilities
import XCTest

/// SPEC-016 §5: a plan runs only after the human approves it in MacGlanz and gives the agent the
/// code shown there, for that plan only and once. Cancel always wins.
final class MCPApprovalTests: XCTestCase {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func harness(clock: any Clock = MockClock(now)) -> MCPTestHarness {
        MCPTestHarness(items: [MCPTestHarness.item("/Users/test/Library/Caches/test/a")], clock: clock)
    }

    /// Plans a clean; returns its token and the code on the user's screen.
    private func plan(_ harness: MCPTestHarness) async throws -> (token: String, code: String) {
        let plan = harness.toolJSON(await harness.callTool("plan_clean", ["modules": ["stub"]]))
        return (try XCTUnwrap(plan?["confirmToken"]?.stringValue), try XCTUnwrap(harness.approvals.pending()?.code))
    }

    private func message(_ reply: [String: JSONValue]) -> String {
        reply["error"]?.objectValue?["message"]?.stringValue ?? ""
    }

    private func clean(_ harness: MCPTestHarness, token: String, code: String? = nil, id: Int = 2) async -> [String: JSONValue] {
        var arguments: [String: JSONValue] = ["confirmToken": .string(token)]
        if let code { arguments["humanCode"] = .string(code) }
        return await harness.callTool("clean", arguments, id: id)
    }

    func testItTakesBothApproveAndTheCodeAndWorksOnce() async throws {
        let harness = harness()
        let (token, code) = try await plan(harness)

        let guessed = await clean(harness, token: token, code: code)
        XCTAssertTrue(message(guessed).contains("CONFIRMATION_REQUIRED"), "a guessed code is worth nothing before Approve")

        try harness.approvals.decide(AgentDecision(code: code, approved: true, decidedAt: Self.now))
        for wrong in [nil, "GLZ-ZZZZ"] {
            let reply = await clean(harness, token: token, code: wrong)
            XCTAssertTrue(message(reply).contains("CONFIRMATION_REQUIRED"))
        }
        XCTAssertTrue(harness.trash.calls.moved.isEmpty, "nothing moves before the human gives the code")
        XCTAssertEqual(try harness.approvals.pending()?.code, code, "the app still shows the code")

        _ = await clean(harness, token: token, code: code)
        XCTAssertEqual(harness.trash.calls.moved.count, 1)
        XCTAssertNil(try harness.approvals.pending(), "the app stops showing a used code")

        let again = await clean(harness, token: token, code: code)
        XCTAssertTrue(message(again).contains("CONFIRMATION_REQUIRED"))
        XCTAssertEqual(harness.trash.calls.moved.count, 1)
    }

    func testApprovingOnePlanDoesNotApproveAnother() async throws {
        let harness = harness()
        let first = try await plan(harness)
        let second = try await plan(harness)
        try harness.approvals.decide(AgentDecision(code: first.code, approved: true, decidedAt: Self.now))

        for code in [first.code, second.code] {
            let reply = await clean(harness, token: second.token, code: code)
            XCTAssertTrue(message(reply).contains("CONFIRMATION_REQUIRED"))
        }
        XCTAssertTrue(harness.trash.calls.moved.isEmpty)

        _ = await clean(harness, token: first.token, code: first.code)
        XCTAssertEqual(harness.trash.calls.moved.count, 1)
        XCTAssertEqual(try harness.approvals.pending()?.code, second.code, "the newer request stays on the screen")
    }

    func testAnOldAnswerWithTheSameCodeIsIgnored() async throws {
        let harness = harness()
        let (token, code) = try await plan(harness)
        try harness.approvals.decide(AgentDecision(code: code, approved: true, decidedAt: Self.now - 60))

        let reply = await clean(harness, token: token, code: code)

        XCTAssertTrue(message(reply).contains("CONFIRMATION_REQUIRED"))
        XCTAssertTrue(harness.trash.calls.moved.isEmpty)
    }

    func testAnAnswerSavedInWholeSecondsStillCounts() async throws {
        let harness = harness(clock: MockClock(Self.now + 0.9))
        let (token, code) = try await plan(harness)
        try harness.approvals.decide(AgentDecision(code: code, approved: true, decidedAt: Self.now))

        _ = await clean(harness, token: token, code: code)

        XCTAssertEqual(harness.trash.calls.moved.count, 1)
    }

    func testGuessingTheCodeDropsTheRequest() async throws {
        let harness = harness()
        let (token, code) = try await plan(harness)
        try harness.approvals.decide(AgentDecision(code: code, approved: true, decidedAt: Self.now))

        for attempt in 1...ConfirmationService.maxCodeAttempts {
            XCTAssertNotNil(try harness.approvals.pending(), "attempt \(attempt) still has a request")
            let reply = await clean(harness, token: token, code: "GLZ-0000", id: attempt)
            let isLast = attempt == ConfirmationService.maxCodeAttempts
            XCTAssertTrue(message(reply).contains(isLast ? "Too many wrong codes" : "not the code"), message(reply))
        }

        XCTAssertNil(try harness.approvals.pending(), "the code leaves the screen: it no longer works")
        let late = await clean(harness, token: token, code: code)
        XCTAssertTrue(message(late).contains("CONFIRMATION_REQUIRED"))
        XCTAssertTrue(harness.trash.calls.moved.isEmpty)
    }

    func testAPolicyUsesTheTokenUp() async throws {
        let harness = harness()
        let policy = AgentPolicy(label: "nightly", capBytes: 10_000)
        try harness.policies.add(policy)
        let (token, _) = try await plan(harness)
        let arguments: [String: JSONValue] = ["confirmToken": .string(token), "policyId": .string(policy.id.uuidString)]

        _ = await harness.callTool("clean", arguments, id: 2)
        let again = await harness.callTool("clean", arguments, id: 3)

        XCTAssertTrue(message(again).contains("CONFIRMATION_REQUIRED"))
        XCTAssertEqual(harness.trash.calls.moved.count, 1)
    }

    func testCancelBeatsAPolicyAndDropsThePlan() async throws {
        let harness = harness()
        let policy = AgentPolicy(label: "nightly", capBytes: 10_000)
        try harness.policies.add(policy)
        let (token, code) = try await plan(harness)
        try harness.approvals.decide(AgentDecision(code: code, approved: false, decidedAt: Self.now))
        let arguments: [String: JSONValue] = ["confirmToken": .string(token), "policyId": .string(policy.id.uuidString)]

        let reply = await harness.callTool("clean", arguments, id: 2)
        XCTAssertTrue(message(reply).contains("The human cancelled this"))
        let retry = await harness.callTool("clean", arguments, id: 3)
        XCTAssertTrue(message(retry).contains("Unknown or expired"))
        XCTAssertTrue(harness.trash.calls.moved.isEmpty)
    }

    func testTheRequestNamesThePlacesForCleanAndUndo() async throws {
        let harness = harness()
        _ = try await plan(harness)
        let clean = try XCTUnwrap(harness.approvals.pending()?.locations)
        XCTAssertEqual(clean.map(\.path), ["~/Library/Caches/test/a"])

        let operation = try harness.recordUndoableOperation()
        _ = await harness.callTool("undo", ["operationID": .string(operation.uuidString)], id: 2)
        XCTAssertEqual(try harness.approvals.pending()?.locations?.map(\.itemCount), [1])
    }

    func testUndoFollowsTheAnswerInTheApp() async throws {
        for approved in [true, false] {
            let harness = harness()
            let operation = JSONValue.string(try harness.recordUndoableOperation().uuidString)
            let ask = harness.toolJSON(await harness.callTool("undo", ["operationID": operation]))
            let token = try XCTUnwrap(ask?["confirmToken"])
            let code = try XCTUnwrap(harness.approvals.pending()?.code)
            try harness.approvals.decide(AgentDecision(code: code, approved: approved, decidedAt: Self.now))

            _ = await harness.callTool("undo", ["operationID": operation, "confirmToken": token, "humanCode": .string(code)], id: 2)

            XCTAssertEqual(harness.trash.calls.restored.count, approved ? 1 : 0)
        }
    }
}
