// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Observation

/// An AI agent's destructive action waiting for the human (SPEC-016 §5), shown in the menu bar.
@MainActor
@Observable
public final class AgentRequestsModel {
    struct Dependencies {
        let approvals: any AgentApprovalBridging
        let policies: any AgentPolicyStoring
        /// The menu bar agent, which carries the person's answers to the assistant; nil where the build has none.
        let helper: (any AgentLoginItemControlling)?
        let notifier: any RunNotifying
        let clock: any Clock
    }

    public internal(set) var pendingAgentRequest: PendingAgentRequest?
    /// True once the person approved it: only then its code is shown.
    public internal(set) var isAgentRequestApproved = false
    /// Why the last Approve or Cancel did not reach the agent.
    public internal(set) var agentDecisionError: String?
    /// The policies that would let an assistant clean without asking, once the person allows them here.
    public internal(set) var agentPolicies: [AgentPolicy] = []
    public internal(set) var allowedPolicyIDs: Set<UUID> = []
    /// False when the person's answers cannot reach the assistant.
    public internal(set) var canReachAssistant = true
    /// What the person said yes to. In memory only; `AgentLink` answers the MCP server from it.
    @ObservationIgnored public let humanApprovals = HumanApprovals()
    @ObservationIgnored private var grantedPolicyKeys: [UUID: String] = [:]
    @ObservationIgnored var agentApprovalTask: Task<Void, Never>?
    @ObservationIgnored var lastNotifiedAgentCode: String?
    private let events: EventLog
    private let dependencies: Dependencies?

    init(events: EventLog, _ dependencies: Dependencies?) {
        self.events = events
        self.dependencies = dependencies
    }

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
        guard let dependencies else { return }
        let request = (try? dependencies.approvals.pending()).flatMap { request in
            // The MCP token expires after 10 minutes; a stale request must not sit in the UI.
            dependencies.clock.now().timeIntervalSince(request.requestedAt) < Self.agentRequestMaxAge ? request : nil
        }
        let newCode = request?.code
        if newCode != nil, newCode != lastNotifiedAgentCode {
            lastNotifiedAgentCode = newCode
            dependencies.notifier.notify(
                title: loc("An AI assistant wants to clean"),
                body: loc("Open the \(BuildFlavor.appName) menu bar item to review the request and approve or cancel.")
            )
        }
        if newCode == nil { lastNotifiedAgentCode = nil }
        if pendingAgentRequest?.code != newCode { agentDecisionError = nil }
        pendingAgentRequest = request
        // A file can take a yes back (`macglanz-cli cancel`), never give one.
        if let request, let decision = dependencies.approvals.decision(for: request.code),
           !decision.approved, decision.answersRequest(from: request.requestedAt) {
            humanApprovals.withdraw(request.approvalKey)
        }
        isAgentRequestApproved = request.map { humanApprovals.contains($0.approvalKey) } ?? false
        refreshPolicies(dependencies)
        canReachAssistant = (request == nil && agentPolicies.isEmpty) || dependencies.helper?.isRegistered == true
    }

    /// The person allows a policy for as long as the app runs. What is allowed is the policy as
    /// shown: one changed in its file afterwards is another policy.
    public func allowAgentPolicy(_ policy: AgentPolicy) {
        humanApprovals.grant(policy.approvalKey)
        grantedPolicyKeys[policy.id] = policy.approvalKey
        allowedPolicyIDs.insert(policy.id)
        events.record(.agentDecision, ["policy": policy.id.uuidString, "decision": "allowed"])
    }

    private func refreshPolicies(_ dependencies: Dependencies) {
        agentPolicies = ((try? dependencies.policies.policies()) ?? []).filter(\.isActive)
        let current = Dictionary(agentPolicies.map { ($0.id, $0.approvalKey) }) { first, _ in first }
        for (id, key) in grantedPolicyKeys where current[id] != key {
            humanApprovals.withdraw(key)
            grantedPolicyKeys[id] = nil
        }
        allowedPolicyIDs = Set(grantedPolicyKeys.keys)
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
        guard let dependencies else { return }
        do {
            let decision = AgentDecision(code: request.code, approved: approved, decidedAt: dependencies.clock.now())
            try dependencies.approvals.decide(decision)
        } catch {
            agentDecisionError = loc("Your answer could not be saved. Try again.")
            return
        }
        agentDecisionError = nil
        if approved {
            humanApprovals.grant(request.approvalKey)
        } else {
            humanApprovals.withdraw(request.approvalKey)
        }
        events.record(.agentDecision, [
            "code": request.code, "decision": approved ? "approved" : "cancelled", "action": request.action.rawValue
        ])
        isAgentRequestApproved = approved
        if !approved { pendingAgentRequest = nil }
    }
}
