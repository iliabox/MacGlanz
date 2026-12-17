// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// AI agents (SPEC-016): the MCP server publishes destructive actions it wants to run on a local file
/// channel; this watcher picks them up, shows them in the menu bar popover and posts one quiet
/// notification, and the human cancels there or approves, and only then sees the code to type in the chat.
extension AppModel {
    /// How often the watcher looks for a pending agent request.
    static let agentApprovalCheckInterval: Duration = .seconds(2)

    /// Starts the watcher once; runs while the app runs, menu bar item or not.
    public func startAgentApprovalWatcher() {
        guard agentApprovalTask == nil else { return }
        agentApprovalTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshAgentApproval()
                try? await Task.sleep(for: Self.agentApprovalCheckInterval)
            }
        }
    }

    /// A pending request is only valid while its token lives (SPEC-016 §5: 10 minutes).
    static let agentRequestMaxAge: TimeInterval = 10 * 60

    /// Reads the channel once: a new request appears in the UI and as a notification; an answered
    /// or expired one disappears.
    public func refreshAgentApproval() async {
        guard let services else { return }
        let request = (try? services.approvals.pending()).flatMap { request in
            // The MCP token expires after 10 minutes; a stale request must not sit in the UI.
            services.clock.now().timeIntervalSince(request.requestedAt) < Self.agentRequestMaxAge ? request : nil
        }
        let newCode = request?.code
        if newCode != nil, newCode != lastNotifiedAgentCode {
            lastNotifiedAgentCode = newCode
            services.notifier.notify(
                title: loc("An AI assistant wants to clean"),
                body: loc("Open the MacGlanz menu bar item to review the request and approve or cancel.")
            )
        }
        if newCode == nil { lastNotifiedAgentCode = nil }
        if pendingAgentRequest?.code != newCode { agentDecisionError = nil }
        pendingAgentRequest = request
        isAgentRequestApproved = request.map { request in
            guard let decision = services.approvals.decision(for: request.code) else { return false }
            return decision.approved && decision.answersRequest(from: request.requestedAt)
        } ?? false
    }

    /// What the agent wants, in the app's language; the request's own summary is English.
    public static func question(for request: PendingAgentRequest) -> String {
        switch request.action {
        case .clean: loc("Move \(request.itemCount) items to the Trash?")
        case .undo: loc("Put \(request.itemCount) items back from the Trash?")
        }
    }

    /// When the request and its code stop working, as a time of day.
    static func expiryTime(of request: PendingAgentRequest) -> String {
        (request.requestedAt + agentRequestMaxAge).formatted(date: .omitted, time: .shortened)
    }

    /// The human approved: the code appears, and with it the agent may run exactly this plan, once.
    public func approveAgentRequest(_ request: PendingAgentRequest) {
        answer(request, approved: true)
    }

    /// The human cancelled: the server drops the pending plan and refuses its token.
    public func cancelAgentRequest(_ request: PendingAgentRequest) {
        answer(request, approved: false)
    }

    /// An answer that was not saved never reaches the agent, so the request stays on the screen.
    private func answer(_ request: PendingAgentRequest, approved: Bool) {
        guard let services else { return }
        do {
            try services.approvals.decide(AgentDecision(code: request.code, approved: approved, decidedAt: services.clock.now()))
        } catch {
            agentDecisionError = loc("Your answer could not be saved. Try again.")
            return
        }
        agentDecisionError = nil
        logEvent(.agentDecision, [
            "code": request.code, "decision": approved ? "approved" : "cancelled", "action": request.action.rawValue
        ])
        isAgentRequestApproved = approved
        if !approved { pendingAgentRequest = nil }
    }
}
