// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest

@testable import MacGlanzUI

/// SPEC-016 §5 in the app: an agent's request appears with one notification, expires with its
/// token, and only the person's answer is recorded. Nothing here moves a file.
@MainActor
final class AgentApprovalTests: XCTestCase {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func request(_ code: String = "GLZ-AAAA", age: TimeInterval = 0) -> PendingAgentRequest {
        PendingAgentRequest(
            code: code, action: .clean, summary: "Move 2 items (4 KB) to the Trash?", itemCount: 2, totalBytes: 4_000,
            requestedAt: Self.now - age
        )
    }

    func testANewRequestAppearsAndNotifiesOnlyOnce() async throws {
        let fixture = JunkFixture(now: Self.now)
        let model = try fixture.makeModel()
        try fixture.approvals.publish(request())

        await model.refreshAgentApproval()
        await model.refreshAgentApproval()

        XCTAssertEqual(model.pendingAgentRequest, request())
        XCTAssertEqual(fixture.notifier.sent.count, 1, "the watcher runs every 2 seconds; one request is one notification")
        XCTAssertFalse(fixture.notifier.sent.contains { $0.contains("GLZ-AAAA") }, "the code is never put in a notification")
        XCTAssertNil(fixture.approvals.decision(for: "GLZ-AAAA"), "showing a request never answers it")
    }

    func testARequestExpiresWithItsToken() async throws {
        let fixture = JunkFixture(now: Self.now)
        let model = try fixture.makeModel()

        try fixture.approvals.publish(request(age: AppModel.agentRequestMaxAge - 1))
        await model.refreshAgentApproval()
        XCTAssertNotNil(model.pendingAgentRequest)

        try fixture.approvals.publish(request("GLZ-BBBB", age: AppModel.agentRequestMaxAge))
        await model.refreshAgentApproval()
        XCTAssertNil(model.pendingAgentRequest, "a stale request must not be offered for approval")
        XCTAssertEqual(fixture.notifier.sent.count, 1, "an expired request is not announced")
    }

    func testARequestAnsweredElsewhereDisappearsAndTheNextOneNotifiesAgain() async throws {
        let fixture = JunkFixture(now: Self.now)
        let model = try fixture.makeModel()
        try fixture.approvals.publish(request())
        await model.refreshAgentApproval()

        try fixture.approvals.decide(AgentDecision(code: "GLZ-AAAA", approved: false))
        await model.refreshAgentApproval()
        XCTAssertNil(model.pendingAgentRequest)

        try fixture.approvals.publish(request("GLZ-BBBB"))
        await model.refreshAgentApproval()
        XCTAssertEqual(model.pendingAgentRequest?.code, "GLZ-BBBB")
        XCTAssertEqual(fixture.notifier.sent.count, 2)
    }

    func testTheCodeIsShownOnlyAfterApproveAndUntilTheServerIsDone() async throws {
        let (fixture, model) = try await modelShowingARequest()
        XCTAssertFalse(model.isAgentRequestApproved, "no code before Approve")

        model.approveAgentRequest(request())
        XCTAssertTrue(model.isAgentRequestApproved)
        await model.refreshAgentApproval()
        XCTAssertTrue(model.isAgentRequestApproved, "the watcher keeps the code on the screen")
        XCTAssertEqual(model.pendingAgentRequest, request())
        XCTAssertEqual(fixture.notifier.sent.count, 1)

        try fixture.approvals.publish(request("GLZ-BBBB"))
        await model.refreshAgentApproval()
        XCTAssertFalse(model.isAgentRequestApproved, "the next request starts from the beginning")

        try fixture.approvals.publish(nil)
        await model.refreshAgentApproval()
        XCTAssertNil(model.pendingAgentRequest)
        XCTAssertFalse(model.isAgentRequestApproved)
    }

    func testAnOldApprovalWithTheSameCodeDoesNotShowTheCode() async throws {
        let (fixture, model) = try await modelShowingARequest()
        try fixture.approvals.decide(AgentDecision(code: "GLZ-AAAA", approved: true, decidedAt: Self.now - 60))

        await model.refreshAgentApproval()

        XCTAssertFalse(model.isAgentRequestApproved)
    }

    func testAnApprovedRequestCanStillBeCancelled() async throws {
        let (fixture, model) = try await modelShowingARequest()
        model.approveAgentRequest(request())

        model.cancelAgentRequest(request())

        XCTAssertEqual(fixture.approvals.decision(for: "GLZ-AAAA")?.approved, false)
        XCTAssertNil(model.pendingAgentRequest)
        XCTAssertFalse(model.isAgentRequestApproved)
    }

    func testTheCardNamesTheTimeTheCodeStopsWorking() {
        let expected = (Self.now + 600).formatted(date: .omitted, time: .shortened)
        XCTAssertEqual(AppModel.expiryTime(of: request()), expected)
    }

    func testApproveRecordsAndAuditsTheDecision() async throws {
        let (fixture, model) = try await modelShowingARequest()

        model.approveAgentRequest(request())

        XCTAssertEqual(fixture.approvals.decision(for: "GLZ-AAAA")?.approved, true)
        XCTAssertEqual(decisions(in: fixture), [["code": "GLZ-AAAA", "decision": "approved", "action": "clean"]])
        XCTAssertEqual(fixture.trash.calls.moved, [], "approving moves nothing by itself")
    }

    func testCancelRecordsAndAuditsTheRefusal() async throws {
        let (fixture, model) = try await modelShowingARequest()

        model.cancelAgentRequest(request())

        XCTAssertEqual(fixture.approvals.decision(for: "GLZ-AAAA")?.approved, false)
        XCTAssertNil(model.pendingAgentRequest)
        XCTAssertEqual(decisions(in: fixture), [["code": "GLZ-AAAA", "decision": "cancelled", "action": "clean"]])
    }

    func testAnAnswerThatWasNotSavedKeepsTheRequestAndSaysSo() async throws {
        for approve in [true, false] {
            let (fixture, model) = try await modelShowingARequest()
            fixture.approvals.failDecisions(with: CocoaError(.fileWriteOutOfSpace))

            if approve { model.approveAgentRequest(request()) } else { model.cancelAgentRequest(request()) }

            XCTAssertEqual(model.pendingAgentRequest, request(), "the agent got no answer, so the request still waits")
            XCTAssertNotNil(model.agentDecisionError)
            XCTAssertFalse(model.isAgentRequestApproved, "no code without a saved approval")
            XCTAssertEqual(decisions(in: fixture), [], "an answer nobody received is not audited")

            await model.refreshAgentApproval()
            XCTAssertNotNil(model.agentDecisionError, "the watcher does not wipe the message after 2 seconds")

            fixture.approvals.failDecisions(with: nil)
            if approve { model.approveAgentRequest(request()) } else { model.cancelAgentRequest(request()) }
            XCTAssertNil(model.agentDecisionError)
            XCTAssertEqual(model.isAgentRequestApproved, approve)
            XCTAssertEqual(model.pendingAgentRequest == nil, !approve)
            XCTAssertEqual(decisions(in: fixture).count, 1)
        }
    }

    func testTheSaveErrorGoesAwayWithItsRequest() async throws {
        let (fixture, model) = try await modelShowingARequest()
        fixture.approvals.failDecisions(with: CocoaError(.fileWriteOutOfSpace))
        model.approveAgentRequest(request())

        try fixture.approvals.publish(request("GLZ-BBBB"))
        await model.refreshAgentApproval()

        XCTAssertEqual(model.pendingAgentRequest?.code, "GLZ-BBBB")
        XCTAssertNil(model.agentDecisionError)
    }

    func testTheQuestionTellsCleanAndUndoApart() {
        let undo = PendingAgentRequest(code: "GLZ-AAAA", action: .undo, summary: "", itemCount: 2, totalBytes: 1)

        XCTAssertTrue(AppModel.question(for: request()).contains("2"))
        XCTAssertNotEqual(AppModel.question(for: request()), AppModel.question(for: undo))
    }

    func testTheWatcherPicksUpARequestAndStartsOnce() async throws {
        let fixture = JunkFixture(now: Self.now)
        let model = try fixture.makeModel()
        try fixture.approvals.publish(request())

        model.startAgentApprovalWatcher()
        let first = try XCTUnwrap(model.agentApprovalTask)
        model.startAgentApprovalWatcher()
        defer { first.cancel() }

        XCTAssertEqual(model.agentApprovalTask, first, "a second start keeps the running watcher")
        for _ in 0..<10_000 where model.pendingAgentRequest == nil { await Task.yield() }
        XCTAssertEqual(model.pendingAgentRequest?.code, "GLZ-AAAA")
    }

    private func modelShowingARequest() async throws -> (JunkFixture, AppModel) {
        let fixture = JunkFixture(now: Self.now)
        let model = try fixture.makeModel()
        try fixture.approvals.publish(request())
        await model.refreshAgentApproval()
        XCTAssertNotNil(model.pendingAgentRequest)
        return (fixture, model)
    }

    private func decisions(in fixture: JunkFixture) -> [[String: String]] {
        fixture.audit.recorded.filter { $0.type == .agentDecision }.map(\.details)
    }
}
