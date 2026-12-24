// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// A destructive action an AI agent asked to run, waiting for the human (SPEC-016 §5).
/// The MCP server publishes it; the MacGlanz UI (menu bar popover) reads it and answers with an
/// `AgentDecision`; `macglanz-cli cancel` can cancel it too. The short `code` (`GLZ-XXXX`) is shown
/// only on the user's own screen and only after they press Approve there, never in the agent
/// channel — that is the anti-prompt-injection control.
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
        // The files keep whole seconds, and the app must read back exactly what was published.
        self.requestedAt = Date(timeIntervalSince1970: requestedAt.timeIntervalSince1970.rounded(.down))
    }
}

/// The human's answer to a `PendingAgentRequest`, written by the MacGlanz UI or the CLI. A file is
/// believed only when it says no: the yes is asked from the app itself (`HumanApprovalChecking`).
public struct AgentDecision: Codable, Sendable, Equatable {
    public let code: String
    public let approved: Bool
    public let decidedAt: Date

    public init(code: String, approved: Bool, decidedAt: Date = Date()) {
        self.code = code
        self.approved = approved
        self.decidedAt = decidedAt
    }

    /// Whether this answers a request made at `date`. Codes are short and answers stay in the file,
    /// so an answer from before the request belongs to an older one that had the same code.
    public func answersRequest(from date: Date) -> Bool {
        // The files keep whole seconds.
        decidedAt.timeIntervalSince(date) > -1
    }
}

/// The local file channel between the `macglanz-mcp` process and the MacGlanz app / CLI
/// (SPEC-016 §5). Local files only — no network, no credentials (REQ-MCP-02).
public protocol AgentApprovalBridging: Sendable {
    /// Publishes (or replaces) the request waiting for the human; nil clears it.
    func publish(_ request: PendingAgentRequest?) throws
    /// The request currently waiting, if any.
    func pending() throws -> PendingAgentRequest?
    /// Records the human's decision for `code`. A cancelled request no longer waits; an approved one
    /// does, with its code on the screen, until the server has run it.
    func decide(_ decision: AgentDecision) throws
    /// The decision for `code`, if the human already answered.
    func decision(for code: String) -> AgentDecision?
}
