// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// AI agents (SPEC-016): the MCP server publishes destructive actions it wants to run on a local file
/// channel; this watcher picks them up, shows the code in the menu bar popover and posts one quiet
/// notification, and the human approves or cancels there (or via `macglanz-cli approve` / `cancel`).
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
                body: loc("Open the MacGlanz menu bar item to review the code and approve or cancel.")
            )
        }
        if newCode == nil { lastNotifiedAgentCode = nil }
        pendingAgentRequest = request
    }

    /// The human approved: record the decision (the agent still needs the code it was given in chat).
    public func approveAgentRequest(_ request: PendingAgentRequest) {
        guard let services else { return }
        try? services.approvals.decide(AgentDecision(code: request.code, approved: true))
        logEvent(.agentDecision, ["code": request.code, "decision": "approved", "action": request.action.rawValue])
        pendingAgentRequest = nil
    }

    /// The human cancelled: the server drops the pending plan and refuses its token.
    public func cancelAgentRequest(_ request: PendingAgentRequest) {
        guard let services else { return }
        try? services.approvals.decide(AgentDecision(code: request.code, approved: false))
        logEvent(.agentDecision, ["code": request.code, "decision": "cancelled", "action": request.action.rawValue])
        pendingAgentRequest = nil
    }
}
