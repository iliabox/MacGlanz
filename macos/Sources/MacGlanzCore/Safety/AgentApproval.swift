// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// A destructive action an AI agent asked to run, waiting for the human (SPEC-016 §5).
/// The MCP server publishes it; the MacGlanz UI (menu bar popover) and the CLI
/// (`macglanz-cli approve` / `macglanz-cli cancel`) read it and answer with an `AgentDecision`.
/// The short `code` (`GLZ-XXXX`) is shown only on the user's own screen, never in the
/// agent channel — that is the anti-prompt-injection control.
public struct PendingAgentRequest: Codable, Sendable, Equatable {
    public enum Action: String, Codable, Sendable {
        case clean
        case undo
    }

    public let code: String
    public let action: Action
    /// One line the user can read, e.g. "Move 12 items (3.4 GB) to the Trash?"
    public let summary: String
    public let itemCount: Int
    public let totalBytes: Int64
    /// Where the items are; nil in a request from an older server.
    public let locations: [AgentRequestLocation]?
    /// For `undo`: the history operation id.
    public let operationID: String?
    public let requestedAt: Date

    public init(
        code: String, action: Action, summary: String, itemCount: Int, totalBytes: Int64,
        locations: [AgentRequestLocation]? = nil, operationID: String? = nil, requestedAt: Date = Date()
    ) {
        self.code = code
        self.action = action
        self.summary = summary
        self.itemCount = itemCount
        self.totalBytes = totalBytes
        self.locations = locations
        self.operationID = operationID
        self.requestedAt = requestedAt
    }
}

/// The human's answer to a `PendingAgentRequest`, written by the MacGlanz UI or the CLI.
public struct AgentDecision: Codable, Sendable, Equatable {
    public let code: String
    public let approved: Bool
    public let decidedAt: Date

    public init(code: String, approved: Bool, decidedAt: Date = Date()) {
        self.code = code
        self.approved = approved
        self.decidedAt = decidedAt
    }
}

/// The local file channel between the `macglanz-mcp` process and the MacGlanz app / CLI
/// (SPEC-016 §5). Local files only — no network, no credentials (REQ-MCP-02).
public protocol AgentApprovalBridging: Sendable {
    /// Publishes (or replaces) the request waiting for the human; nil clears it.
    func publish(_ request: PendingAgentRequest?) throws
    /// The request currently waiting, if any.
    func pending() throws -> PendingAgentRequest?
    /// Records the human's decision for `code`.
    func decide(_ decision: AgentDecision) throws
    /// The decision for `code`, if the human already answered.
    func decision(for code: String) -> AgentDecision?
}
