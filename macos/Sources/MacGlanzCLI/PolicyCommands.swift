// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// `macglanz-cli policy …` (SPEC-016 REQ-MCP-13): pre-authorized, local, revocable agent policies.
/// `policy allow` stores one in Application Support; the MCP server's `clean` then accepts its id
/// instead of a human code, still bounded by safe rules and the cap. Every change is audited.
struct PolicyCommand {
    struct Dependencies {
        let console: any Console
        let audit: any AuditLogging
        let policies: any AgentPolicyStoring
        let clock: any Clock
    }

    let dependencies: Dependencies

    func run(_ action: PolicyAction) throws -> ExitCode {
        switch action {
        case .allow(let rules, let capBytes, let label):
            let policy = AgentPolicy(label: label, capBytes: capBytes, createdAt: dependencies.clock.now())
            do {
                try dependencies.policies.add(policy)
            } catch {
                throw CommandFailure.runtime("Could not save the policy: \(String(describing: error))")
            }
            dependencies.audit.append(AuditEvent(
                time: dependencies.clock.now(), type: .settingsChanged, actor: .user,
                details: ["setting": "agentPolicy", "action": "allow", "policy": policy.id.uuidString,
                          "rules": rules, "capBytes": "\(capBytes)"]
            ))
            dependencies.console.write(
                "Policy \(policy.id.uuidString) allowed: rules=\(rules), cap=\(CLIText.size(capBytes)). "
                    + "Revoke with: macglanz-cli policy revoke \(policy.id.uuidString)\n"
            )
            return .success
        case .list:
            let policies = try dependencies.policies.policies().sorted { $0.createdAt > $1.createdAt }
            if policies.isEmpty {
                dependencies.console.log("No agent policies yet. Create one: macglanz-cli policy allow --rules safe --cap 10GB\n")
            } else {
                dependencies.console.write(policies.map { line(for: $0) + "\n" }.joined())
            }
            return .success
        case .revoke(let id):
            guard let uuid = UUID(uuidString: id) else {
                throw CommandFailure.usage("'\(id)' is not a policy id (see 'macglanz-cli policy list').")
            }
            let existing = try dependencies.policies.policies()
            guard existing.contains(where: { $0.id == uuid && $0.isActive }) else {
                throw CommandFailure.runtime("No active policy with id \(id).")
            }
            do {
                try dependencies.policies.revoke(id: uuid, at: dependencies.clock.now())
            } catch {
                throw CommandFailure.runtime("Could not revoke the policy: \(String(describing: error))")
            }
            dependencies.audit.append(AuditEvent(
                time: dependencies.clock.now(), type: .settingsChanged, actor: .user,
                details: ["setting": "agentPolicy", "action": "revoke", "policy": id]
            ))
            dependencies.console.write("Policy \(id) revoked. It approves nothing from now on.\n")
            return .success
        }
    }

    private func line(for policy: AgentPolicy) -> String {
        let state = policy.isActive ? "active" : "revoked"
        return "\(policy.id.uuidString)  \(state)  rules=safe  cap=\(CLIText.size(policy.capBytes))  \"\(policy.label)\""
    }
}

/// `macglanz-cli cancel GLZ-XXXX` (SPEC-016 §5): drops an agent's plan from the Terminal. There is no
/// `approve`: the human approves in the app, where the plan is on the screen.
struct CancelCommand {
    struct Dependencies {
        let console: any Console
        let audit: any AuditLogging
        let approvals: any AgentApprovalBridging
        let clock: any Clock
    }

    let dependencies: Dependencies

    func run(code: String) throws -> ExitCode {
        do {
            try dependencies.approvals.decide(AgentDecision(code: code, approved: false, decidedAt: dependencies.clock.now()))
        } catch {
            throw CommandFailure.runtime("Could not record the decision: \(String(describing: error))")
        }
        dependencies.audit.append(AuditEvent(
            time: dependencies.clock.now(), type: .agentDecision, actor: .user,
            details: ["code": code, "decision": "cancelled"]
        ))
        dependencies.console.write("Cancelled \(code); the agent's plan is dropped.\n")
        return .success
    }
}
