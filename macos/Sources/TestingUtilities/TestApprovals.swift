// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// In-memory agent policies for tests (SPEC-016 REQ-MCP-13).
public final class StubAgentPolicyStore: AgentPolicyStoring {
    private struct State {
        var list: [AgentPolicy] = []
    }

    private let state: Mutex<State>

    public init(_ initial: [AgentPolicy] = []) {
        state = Mutex(State(list: initial))
    }

    public func policies() throws -> [AgentPolicy] {
        state.withLock { $0.list }
    }

    public func add(_ policy: AgentPolicy) throws {
        state.withLock { $0.list.append(policy) }
    }

    public func revoke(id: UUID, at date: Date) throws {
        state.withLock { state in
            if let index = state.list.firstIndex(where: { $0.id == id }) {
                state.list[index] = state.list[index].revoked(at: date)
            }
        }
    }

    public func activePolicy(id: UUID) throws -> AgentPolicy? {
        try policies().first { $0.id == id && $0.isActive }
    }
}

/// In-memory approval bridge for tests (SPEC-016 §5): records what the server published and answers.
public final class StubApprovalBridge: AgentApprovalBridging {
    private struct State {
        var pending: PendingAgentRequest?
        var decisions: [String: AgentDecision] = [:]
        var published: [PendingAgentRequest?] = []
        var decideError: (any Error)?
    }

    private let state: Mutex<State>

    public init() {
        state = Mutex(State())
    }

    public var published: [PendingAgentRequest?] { state.withLock { $0.published } }

    /// Makes `decide` fail, like a full disk; nil makes it work again.
    public func failDecisions(with error: (any Error)?) {
        state.withLock { $0.decideError = error }
    }

    public func publish(_ request: PendingAgentRequest?) throws {
        state.withLock { state in
            state.pending = request
            state.published.append(request)
        }
    }

    public func pending() throws -> PendingAgentRequest? {
        state.withLock { $0.pending }
    }

    public func decide(_ decision: AgentDecision) throws {
        try state.withLock { state in
            if let error = state.decideError { throw error }
            state.decisions[decision.code] = decision
            if !decision.approved, state.pending?.code == decision.code { state.pending = nil }
        }
    }

    public func decision(for code: String) -> AgentDecision? {
        state.withLock { $0.decisions[code] }
    }
}
