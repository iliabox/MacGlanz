// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// The human's say over a destructive call: the request on their screen and their answer to it.
struct ConfirmationGate: Sendable {
    let confirmations: ConfirmationService
    let policies: any AgentPolicyStoring
    let approvals: any AgentApprovalBridging
    /// The yes comes from the running app, never from a file.
    let human: any HumanApprovalChecking

    /// Puts a request on the human's screen.
    func publish(_ request: PendingAgentRequest, token: String) throws {
        confirmations.bind(approvalKey: request.approvalKey, to: token)
        try approvals.publish(request)
    }

    /// Lets a destructive call through, or throws. The human's Cancel always wins. Then it takes a
    /// pre-authorized policy (returned), or both Approve in MacGlanz and the code it shows after that,
    /// typed in the chat: a guessed code is worth nothing before the human has approved.
    func authorize(
        _ pending: ConfirmationService.Pending, actionHash: String, humanCode: String?, policyID: String?
    ) async throws -> AgentPolicy? {
        let decision = approvals.decision(for: pending.code).flatMap {
            $0.answersRequest(from: pending.issuedAt) ? $0 : nil
        }
        if decision?.approved == false {
            confirmations.cancel(code: pending.code)
            throw MCPError("CONFIRMATION_REQUIRED", "The human cancelled this in MacGlanz. Ask them before you plan it again.")
        }
        let named = policyID.flatMap({ UUID(uuidString: $0) }).flatMap { try? policies.activePolicy(id: $0) }
        if let policy = named, await human.isApproved(policy.approvalKey) {
            guard confirmations.consume(token: pending.token, actionHash: actionHash) else { throw Self.usedToken }
            withdraw(pending)
            return policy
        }
        var approved = false
        if let humanCode, !humanCode.isEmpty, let key = confirmations.approvalKey(for: pending.token) {
            approved = await human.isApproved(key)
        }
        guard approved, let humanCode else {
            let policyHint = named == nil ? "" : " The policy is not allowed yet: the human allows it in the MacGlanz menu bar."
            throw MCPError("CONFIRMATION_REQUIRED",
                           "Ask the human to press Approve in MacGlanz and to type the code it then shows in the chat; "
                               + "pass that code as humanCode (or use a policyId). MacGlanz can pass on their answer only "
                               + "while it runs with its menu bar helper on." + policyHint)
        }
        switch confirmations.check(humanCode: humanCode, token: pending.token, actionHash: actionHash) {
        case .accepted:
            withdraw(pending)
            return nil
        case .wrongCode(let attemptsLeft):
            throw MCPError("CONFIRMATION_REQUIRED",
                           "That is not the code MacGlanz shows. Ask the human to check it; never guess. Attempts left: \(attemptsLeft).")
        case .lockedOut:
            withdraw(pending)
            throw MCPError("CONFIRMATION_REQUIRED",
                           "Too many wrong codes: MacGlanz dropped this request and changed nothing. "
                               + "Tell the human, and ask for a new approval only if they still want it.")
        case .unknown:
            throw Self.usedToken
        }
    }

    private static var usedToken: MCPError {
        MCPError("CONFIRMATION_REQUIRED", "Unknown or expired confirmToken; it works only once. Ask for a new approval.")
    }

    /// Takes a finished request off the human's screen; a newer request stays.
    private func withdraw(_ pending: ConfirmationService.Pending) {
        if (try? approvals.pending())?.code == pending.code { try? approvals.publish(nil) }
    }
}
