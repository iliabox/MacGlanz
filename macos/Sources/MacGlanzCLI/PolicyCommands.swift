// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// `macglanz-cli policy …` (SPEC-016 REQ-MCP-13): pre-authorized, local, revocable agent policies.
/// `policy allow` stores one in Application Support; the MCP server's `clean` then accepts its id
/// instead of a human code, still bounded by safe rules and the cap. Every change is audited.
struct PolicyCommand {
    let services: CLIServices

    func run(_ action: PolicyAction) throws -> ExitCode {
        switch action {
        case .allow(let rules, let capBytes, let label):
            let policy = AgentPolicy(label: label, capBytes: capBytes, createdAt: services.clock.now())
            do {
                try services.policies.add(policy)
            } catch {
                throw CommandFailure.runtime("Could not save the policy: \(String(describing: error))")
            }
            services.audit.append(AuditEvent(
                time: services.clock.now(), type: .settingsChanged, actor: .user,
                details: ["setting": "agentPolicy", "action": "allow", "policy": policy.id.uuidString,
                          "rules": rules, "capBytes": "\(capBytes)"]
            ))
            services.console.write(
                "Policy \(policy.id.uuidString) allowed: rules=\(rules), cap=\(CLIText.size(capBytes)). "
                    + "Revoke with: macglanz-cli policy revoke \(policy.id.uuidString)\n"
            )
            return .success
        case .list:
            let policies = try services.policies.policies().sorted { $0.createdAt > $1.createdAt }
            if policies.isEmpty {
                services.console.log("No agent policies yet. Create one: macglanz-cli policy allow --rules safe --cap 10GB\n")
            } else {
                services.console.write(policies.map { line(for: $0) + "\n" }.joined())
            }
            return .success
        case .revoke(let id):
            guard let uuid = UUID(uuidString: id) else {
                throw CommandFailure.usage("'\(id)' is not a policy id (see 'macglanz-cli policy list').")
            }
            let existing = try services.policies.policies()
            guard existing.contains(where: { $0.id == uuid && $0.isActive }) else {
                throw CommandFailure.runtime("No active policy with id \(id).")
            }
            do {
                try services.policies.revoke(id: uuid, at: services.clock.now())
            } catch {
                throw CommandFailure.runtime("Could not revoke the policy: \(String(describing: error))")
            }
            services.audit.append(AuditEvent(
                time: services.clock.now(), type: .settingsChanged, actor: .user,
                details: ["setting": "agentPolicy", "action": "revoke", "policy": id]
            ))
            services.console.write("Policy \(id) revoked. It approves nothing from now on.\n")
            return .success
        }
    }

    private func line(for policy: AgentPolicy) -> String {
        let state = policy.isActive ? "active" : "revoked"
        return "\(policy.id.uuidString)  \(state)  rules=safe  cap=\(CLIText.size(policy.capBytes))  \"\(policy.label)\""
    }
}

/// `macglanz-cli approve GLZ-XXXX` / `macglanz-cli cancel GLZ-XXXX` (SPEC-016 §5): the human's answer from
/// the Terminal instead of the app's menu bar popover. Cancel also makes the server refuse the code.
struct ApprovalCommand {
    let services: CLIServices

    func run(code: String, approve: Bool) throws -> ExitCode {
        let decision = AgentDecision(code: code, approved: approve)
        do {
            try services.approvals.decide(decision)
        } catch {
            throw CommandFailure.runtime("Could not record the decision: \(String(describing: error))")
        }
        services.audit.append(AuditEvent(
            time: services.clock.now(), type: .agentDecision, actor: .user,
            details: ["code": code, "decision": approve ? "approved" : "cancelled"]
        ))
        services.console.write(approve ? "Approved \(code).\n" : "Cancelled \(code); the agent's plan is dropped.\n")
        return .success
    }
}
