// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// A pre-authorized, local, revocable policy that lets an AI agent run bounded cleans without a
/// per-run human code (SPEC-016 REQ-MCP-13, trust tier 3). Only items found by a `safe` rule,
/// within `capBytes`, may be moved; the Cleaner still enforces SPEC-001 on top.
public struct AgentPolicy: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    /// What the policy is for, shown by `macglanz-cli policy list`.
    public let label: String
    public let capBytes: Int64
    public let createdAt: Date
    /// Set when revoked; a revoked policy approves nothing.
    public var revokedAt: Date?

    public init(
        id: UUID = UUID(), label: String, capBytes: Int64,
        createdAt: Date = Date(), revokedAt: Date? = nil
    ) {
        self.id = id
        self.label = label
        self.capBytes = capBytes
        self.createdAt = createdAt
        self.revokedAt = revokedAt
    }

    public var isActive: Bool { revokedAt == nil }

    public func revoked(at date: Date) -> AgentPolicy {
        AgentPolicy(id: id, label: label, capBytes: capBytes, createdAt: createdAt, revokedAt: date)
    }
}

/// The agent policies as they are read: the agent's server and the menu bar.
public protocol AgentPolicyReading: Sendable {
    func policies() throws -> [AgentPolicy]
    /// The active policy with this id, or nil when unknown or revoked.
    func activePolicy(id: UUID) throws -> AgentPolicy?
}

/// Making and revoking policies: only what the person runs does it.
public protocol AgentPolicyWriting: Sendable {
    func add(_ policy: AgentPolicy) throws
    func revoke(id: UUID, at date: Date) throws
}

/// Where agent policies are stored: locally on the Mac, never sent anywhere (CON-06).
public protocol AgentPolicyStoring: AgentPolicyReading, AgentPolicyWriting {}
