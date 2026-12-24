// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Event types of the audit log (SPEC-014 REQ-AUD-02).
public enum AuditEventType: String, Codable, Sendable, CaseIterable {
    case scanStarted = "scan_started"
    case scanFinished = "scan_finished"
    case ruleLoaded = "rule_loaded"
    case cleanStarted = "clean_started"
    case itemMovedToTrash = "item_moved_to_trash"
    case itemSkipped = "item_skipped"
    case cleanFinished = "clean_finished"
    case undo
    case scheduleRun = "schedule_run"
    case settingsChanged = "settings_changed"
    case logRotated = "log_rotated"
    /// Owner decision 6A: shredding and app quits are logged too.
    case itemShredded = "item_shredded"
    case appQuit = "app_quit"
    /// An AI agent through the MCP server approved or cancelled a pending action (SPEC-016).
    case agentDecision = "agent_decision"
    /// Every MCP tool call is logged with actor "mcp" and the tool name (REQ-MCP-11).
    case mcpToolCall = "mcp_tool_call"
    /// A disk snapshot was stored after a scan (SPEC-015 REQ-HST-01).
    case snapshotSaved = "snapshot_saved"
    /// The snapshot store could not be read or written; the next scan rebuilds it (SPEC-015 §6).
    case snapshotStoreCorrupt = "snapshot_store_corrupt"
    /// The recent-items lists were cleared (SPEC-009 REQ-PRV-03); not undoable.
    case recentItemsCleared = "recent_items_cleared"
    /// The local copy of a cloud item was evicted through the OS mechanism (SPEC-018 REQ-CLD-04);
    /// the file itself stays in the cloud.
    case cloudItemEvicted = "cloud_item_evicted"
}

/// Who caused the event.
public enum AuditActor: String, Codable, Sendable {
    case user
    case schedule
    /// An AI agent acting through the MCP server (SPEC-016 REQ-MCP-11).
    case mcp
}

public struct AuditEvent: Sendable, Equatable {
    public let time: Date
    public let type: AuditEventType
    public let actor: AuditActor
    public let details: [String: String]

    public init(time: Date, type: AuditEventType, actor: AuditActor, details: [String: String] = [:]) {
        self.time = time
        self.type = type
        self.actor = actor
        self.details = details
    }
}

/// Appends to the local audit log; never sends it anywhere (CON-06). Never throws: logging must
/// not stop a scan or a clean.
public protocol AuditLogging: Sendable {
    func append(_ event: AuditEvent)
}

/// The result of checking the hash chain (REQ-AUD-07). The chain has no key, so `valid` means that no
/// line but the last was edited, not that the log is untouched.
public enum AuditVerification: Equatable, Sendable {
    case valid(lines: Int)
    /// The first line whose `prevHash` does not match the line before it (counted from 1).
    case broken(line: Int)
}

/// A log that can also be read back and checked (the Activity tab, SPEC-014 REQ-AUD-04).
public protocol AuditLogStore: AuditLogging {
    func events() throws -> [AuditEvent]
    func verify() -> AuditVerification
}

/// For callers that keep no log (the CLI's tests, previews).
public struct NoAuditLog: AuditLogging {
    public init() {}

    public func append(_ event: AuditEvent) {}
}
