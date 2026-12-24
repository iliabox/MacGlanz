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

        await model.agentRequests.refreshAgentApproval()
        await model.agentRequests.refreshAgentApproval()

        XCTAssertEqual(model.agentRequests.pendingAgentRequest, request())
        XCTAssertEqual(fixture.notifier.sent.count, 1, "the watcher runs every 2 seconds; one request is one notification")
        XCTAssertFalse(fixture.notifier.sent.contains { $0.contains("GLZ-AAAA") }, "the code is never put in a notification")
        XCTAssertNil(fixture.approvals.decision(for: "GLZ-AAAA"), "showing a request never answers it")
    }

    func testARequestExpiresWithItsToken() async throws {
        let fixture = JunkFixture(now: Self.now)
        let model = try fixture.makeModel()

        try fixture.approvals.publish(request(age: AgentRequestsModel.agentRequestMaxAge - 1))
        await model.agentRequests.refreshAgentApproval()
        XCTAssertNotNil(model.agentRequests.pendingAgentRequest)

        try fixture.approvals.publish(request("GLZ-BBBB", age: AgentRequestsModel.agentRequestMaxAge))
        await model.agentRequests.refreshAgentApproval()
        XCTAssertNil(model.agentRequests.pendingAgentRequest, "a stale request must not be offered for approval")
        XCTAssertEqual(fixture.notifier.sent.count, 1, "an expired request is not announced")
    }

    func testARequestAnsweredElsewhereDisappearsAndTheNextOneNotifiesAgain() async throws {
        let fixture = JunkFixture(now: Self.now)
        let model = try fixture.makeModel()
        try fixture.approvals.publish(request())
        await model.agentRequests.refreshAgentApproval()

        try fixture.approvals.decide(AgentDecision(code: "GLZ-AAAA", approved: false))
        await model.agentRequests.refreshAgentApproval()
        XCTAssertNil(model.agentRequests.pendingAgentRequest)

        try fixture.approvals.publish(request("GLZ-BBBB"))
        await model.agentRequests.refreshAgentApproval()
        XCTAssertEqual(model.agentRequests.pendingAgentRequest?.code, "GLZ-BBBB")
        XCTAssertEqual(fixture.notifier.sent.count, 2)
    }

    func testTheCodeIsShownOnlyAfterApproveAndUntilTheServerIsDone() async throws {
        let (fixture, model) = try await modelShowingARequest()
        XCTAssertFalse(model.agentRequests.isAgentRequestApproved, "no code before Approve")

        model.agentRequests.approveAgentRequest(request())
        XCTAssertTrue(model.agentRequests.isAgentRequestApproved)
        await model.agentRequests.refreshAgentApproval()
        XCTAssertTrue(model.agentRequests.isAgentRequestApproved, "the watcher keeps the code on the screen")
        XCTAssertEqual(model.agentRequests.pendingAgentRequest, request())
        XCTAssertEqual(fixture.notifier.sent.count, 1)

        try fixture.approvals.publish(request("GLZ-BBBB"))
        await model.agentRequests.refreshAgentApproval()
        XCTAssertFalse(model.agentRequests.isAgentRequestApproved, "the next request starts from the beginning")

        try fixture.approvals.publish(nil)
        await model.agentRequests.refreshAgentApproval()
        XCTAssertNil(model.agentRequests.pendingAgentRequest)
        XCTAssertFalse(model.agentRequests.isAgentRequestApproved)
    }

    func testAnOldApprovalWithTheSameCodeDoesNotShowTheCode() async throws {
        let (fixture, model) = try await modelShowingARequest()
        try fixture.approvals.decide(AgentDecision(code: "GLZ-AAAA", approved: true, decidedAt: Self.now - 60))

        await model.agentRequests.refreshAgentApproval()

        XCTAssertFalse(model.agentRequests.isAgentRequestApproved)
    }

    func testAnApprovalWrittenByAnotherProgramShowsNoCode() async throws {
        let (fixture, model) = try await modelShowingARequest()
        try fixture.approvals.decide(AgentDecision(code: "GLZ-AAAA", approved: true, decidedAt: Self.now))

        await model.agentRequests.refreshAgentApproval()

        XCTAssertFalse(model.agentRequests.isAgentRequestApproved)
    }

    func testApproveIsWhatTheServerIsToldAndCancelTakesItBack() async throws {
        let (fixture, model) = try await modelShowingARequest()
        let approvals = model.agentRequests.humanApprovals

        model.agentRequests.approveAgentRequest(request())
        XCTAssertTrue(approvals.contains(request().approvalKey))

        // `macglanz-cli cancel` writes its no to the file.
        try fixture.approvals.decide(AgentDecision(code: "GLZ-AAAA", approved: false, decidedAt: Self.now))
        try fixture.approvals.publish(request())
        await model.agentRequests.refreshAgentApproval()

        XCTAssertFalse(approvals.contains(request().approvalKey))
        XCTAssertFalse(model.agentRequests.isAgentRequestApproved)
    }

    func testAPolicyCountsOnlyAfterAllowAndAsItWasShown() async throws {
        let fixture = JunkFixture(now: Self.now)
        let model = try fixture.makeModel()
        let policy = AgentPolicy(label: "nightly", capBytes: 1_000, createdAt: Self.now)
        try fixture.policies.add(policy)
        await model.agentRequests.refreshAgentApproval()
        XCTAssertEqual(model.agentRequests.agentPolicies, [policy])
        XCTAssertFalse(model.agentRequests.humanApprovals.contains(policy.approvalKey))
        XCTAssertFalse(model.agentRequests.canReachAssistant, "the menu bar agent is off")

        try fixture.agentLoginItem.setRegistered(true)
        model.agentRequests.allowAgentPolicy(policy)
        await model.agentRequests.refreshAgentApproval()
        XCTAssertTrue(model.agentRequests.humanApprovals.contains(policy.approvalKey))
        XCTAssertEqual(model.agentRequests.allowedPolicyIDs, [policy.id])
        XCTAssertTrue(model.agentRequests.canReachAssistant)

        try fixture.policies.revoke(id: policy.id, at: Self.now)
        await model.agentRequests.refreshAgentApproval()
        XCTAssertFalse(model.agentRequests.humanApprovals.contains(policy.approvalKey))
        XCTAssertEqual(model.agentRequests.allowedPolicyIDs, [])
        XCTAssertEqual(model.agentRequests.agentPolicies, [])
    }

    func testAnApprovedRequestCanStillBeCancelled() async throws {
        let (fixture, model) = try await modelShowingARequest()
        model.agentRequests.approveAgentRequest(request())

        model.agentRequests.cancelAgentRequest(request())

        XCTAssertEqual(fixture.approvals.decision(for: "GLZ-AAAA")?.approved, false)
        XCTAssertNil(model.agentRequests.pendingAgentRequest)
        XCTAssertFalse(model.agentRequests.isAgentRequestApproved)
    }

    func testTheCardNamesTheTimeTheCodeStopsWorking() {
        let expected = (Self.now + 600).formatted(date: .omitted, time: .shortened)
        XCTAssertEqual(AgentRequestsModel.expiryTime(of: request()), expected)
    }

    func testApproveRecordsAndAuditsTheDecision() async throws {
        let (fixture, model) = try await modelShowingARequest()

        model.agentRequests.approveAgentRequest(request())

        XCTAssertEqual(fixture.approvals.decision(for: "GLZ-AAAA")?.approved, true)
        XCTAssertEqual(decisions(in: fixture), [["code": "GLZ-AAAA", "decision": "approved", "action": "clean"]])
        XCTAssertEqual(fixture.trash.calls.moved, [], "approving moves nothing by itself")
    }

    func testCancelRecordsAndAuditsTheRefusal() async throws {
        let (fixture, model) = try await modelShowingARequest()

        model.agentRequests.cancelAgentRequest(request())

        XCTAssertEqual(fixture.approvals.decision(for: "GLZ-AAAA")?.approved, false)
        XCTAssertNil(model.agentRequests.pendingAgentRequest)
        XCTAssertEqual(decisions(in: fixture), [["code": "GLZ-AAAA", "decision": "cancelled", "action": "clean"]])
    }

    func testAnAnswerThatWasNotSavedKeepsTheRequestAndSaysSo() async throws {
        for approve in [true, false] {
            let (fixture, model) = try await modelShowingARequest()
            fixture.approvals.failDecisions(with: CocoaError(.fileWriteOutOfSpace))

            if approve { model.agentRequests.approveAgentRequest(request()) } else { model.agentRequests.cancelAgentRequest(request()) }

            XCTAssertEqual(model.agentRequests.pendingAgentRequest, request(), "the agent got no answer, so the request still waits")
            XCTAssertNotNil(model.agentRequests.agentDecisionError)
            XCTAssertFalse(model.agentRequests.isAgentRequestApproved, "no code without a saved approval")
            XCTAssertEqual(decisions(in: fixture), [], "an answer nobody received is not audited")

            await model.agentRequests.refreshAgentApproval()
            XCTAssertNotNil(model.agentRequests.agentDecisionError, "the watcher does not wipe the message after 2 seconds")

            fixture.approvals.failDecisions(with: nil)
            if approve { model.agentRequests.approveAgentRequest(request()) } else { model.agentRequests.cancelAgentRequest(request()) }
            XCTAssertNil(model.agentRequests.agentDecisionError)
            XCTAssertEqual(model.agentRequests.isAgentRequestApproved, approve)
            XCTAssertEqual(model.agentRequests.pendingAgentRequest == nil, !approve)
            XCTAssertEqual(decisions(in: fixture).count, 1)
        }
    }

    func testTheSaveErrorGoesAwayWithItsRequest() async throws {
        let (fixture, model) = try await modelShowingARequest()
        fixture.approvals.failDecisions(with: CocoaError(.fileWriteOutOfSpace))
        model.agentRequests.approveAgentRequest(request())

        try fixture.approvals.publish(request("GLZ-BBBB"))
        await model.agentRequests.refreshAgentApproval()

        XCTAssertEqual(model.agentRequests.pendingAgentRequest?.code, "GLZ-BBBB")
        XCTAssertNil(model.agentRequests.agentDecisionError)
    }

    func testTheQuestionTellsCleanAndUndoApart() {
        let undo = PendingAgentRequest(code: "GLZ-AAAA", action: .undo, summary: "", itemCount: 2, totalBytes: 1)

        XCTAssertTrue(AgentRequestsModel.question(for: request()).contains("2"))
        XCTAssertNotEqual(AgentRequestsModel.question(for: request()), AgentRequestsModel.question(for: undo))
    }

    func testTheWatcherPicksUpARequestAndStartsOnce() async throws {
        let fixture = JunkFixture(now: Self.now)
        let model = try fixture.makeModel()
        try fixture.approvals.publish(request())

        model.agentRequests.startAgentApprovalWatcher()
        let first = try XCTUnwrap(model.agentRequests.agentApprovalTask)
        model.agentRequests.startAgentApprovalWatcher()
        defer { first.cancel() }

        XCTAssertEqual(model.agentRequests.agentApprovalTask, first, "a second start keeps the running watcher")
        for _ in 0..<10_000 where model.agentRequests.pendingAgentRequest == nil { await Task.yield() }
        XCTAssertEqual(model.agentRequests.pendingAgentRequest?.code, "GLZ-AAAA")
    }

    private func modelShowingARequest() async throws -> (JunkFixture, AppModel) {
        let fixture = JunkFixture(now: Self.now)
        let model = try fixture.makeModel()
        try fixture.approvals.publish(request())
        await model.agentRequests.refreshAgentApproval()
        XCTAssertNotNil(model.agentRequests.pendingAgentRequest)
        return (fixture, model)
    }

    private func decisions(in fixture: JunkFixture) -> [[String: String]] {
        fixture.audit.recorded.filter { $0.type == .agentDecision }.map(\.details)
    }
}
