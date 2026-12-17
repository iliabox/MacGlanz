// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

extension ToolRouter {
    /// Lets a destructive call through, or throws. The human's Cancel always wins; then one of
    /// these is enough: a pre-authorized policy (returned), Approve in MacGlanz or
    /// `macglanz-cli approve`, or the code from the user's screen typed in the chat.
    func authorize(
        _ pending: ConfirmationService.Pending, actionHash: String, humanCode: String?, policyID: String?
    ) throws -> AgentPolicy? {
        let decision = decision(for: pending)
        if decision?.approved == false {
            confirmations.cancel(code: pending.code)
            throw MCPError("CONFIRMATION_REQUIRED", "The human cancelled this in MacGlanz. Ask them before you plan it again.")
        }
        if let id = policyID.flatMap({ UUID(uuidString: $0) }), let policy = try? services.policies.activePolicy(id: id) {
            return policy
        }
        let code = decision?.approved == true ? pending.code : humanCode
        guard let code, confirmations.verifyAndConsume(
            token: pending.token, actionHash: actionHash, humanCode: code, cancelled: false
        ) else {
            throw MCPError("CONFIRMATION_REQUIRED",
                           "The human has to approve this in MacGlanz first, or give you the code shown there "
                               + "as humanCode (or use a policyId).")
        }
        return nil
    }

    /// The human's answer to this very request. Codes are short and answers stay in the file, so an
    /// answer from before the request belongs to an older one that happened to have the same code.
    private func decision(for pending: ConfirmationService.Pending) -> AgentDecision? {
        guard let decision = services.approvals.decision(for: pending.code) else { return nil }
        // The file keeps whole seconds.
        return decision.decidedAt.timeIntervalSince(pending.issuedAt) > -1 ? decision : nil
    }
}
