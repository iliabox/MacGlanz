// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

extension ToolRouter {
    /// Lets a destructive call through, or throws. The human's Cancel always wins. Then it takes a
    /// pre-authorized policy (returned), or both Approve in MacGlanz and the code it shows after that,
    /// typed in the chat: a guessed code is worth nothing before the human has approved.
    func authorize(
        _ pending: ConfirmationService.Pending, actionHash: String, humanCode: String?, policyID: String?
    ) throws -> AgentPolicy? {
        let decision = services.approvals.decision(for: pending.code).flatMap {
            $0.answersRequest(from: pending.issuedAt) ? $0 : nil
        }
        if decision?.approved == false {
            confirmations.cancel(code: pending.code)
            throw MCPError("CONFIRMATION_REQUIRED", "The human cancelled this in MacGlanz. Ask them before you plan it again.")
        }
        if let id = policyID.flatMap({ UUID(uuidString: $0) }), let policy = try? services.policies.activePolicy(id: id) {
            withdraw(pending)
            return policy
        }
        guard decision?.approved == true, let humanCode, confirmations.verifyAndConsume(
            token: pending.token, actionHash: actionHash, humanCode: humanCode, cancelled: false
        ) else {
            throw MCPError("CONFIRMATION_REQUIRED",
                           "Ask the human to press Approve in MacGlanz and to type the code it then shows in the chat; "
                               + "pass that code as humanCode (or use a policyId).")
        }
        withdraw(pending)
        return nil
    }

    /// Takes an authorized request off the human's screen; a newer request stays.
    private func withdraw(_ pending: ConfirmationService.Pending) {
        if (try? services.approvals.pending())?.code == pending.code { try? services.approvals.publish(nil) }
    }
}
