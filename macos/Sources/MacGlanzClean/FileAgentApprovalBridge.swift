// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// The local file channel between the `macglanz-mcp` process and the MacGlanz app / CLI
/// (SPEC-016 §5): one pending-request file and one decision file in Application Support.
/// Local files only — no network listener, no credentials (REQ-MCP-02).
public final class FileAgentApprovalBridge: AgentApprovalBridging {
    private let pendingURL: URL
    private let decisionsURL: URL
    private let store: any FileSystemProviding & FileWriting

    public init(pendingURL: URL, decisionsURL: URL, store: any FileSystemProviding & FileWriting) {
        self.pendingURL = pendingURL
        self.decisionsURL = decisionsURL
        self.store = store
    }

    /// `~/Library/Application Support/<bundle id>/mcp-pending.json` and `mcp-decisions.json`.
    public static func defaultLocations(bundleID: String = "dev.aistra.macglanz") -> (pending: URL, decisions: URL) {
        let folder = URL.applicationSupportDirectory
            .appending(component: bundleID, directoryHint: .isDirectory)
        return (
            folder.appending(component: "mcp-pending.json", directoryHint: .notDirectory),
            folder.appending(component: "mcp-decisions.json", directoryHint: .notDirectory)
        )
    }

    public static func `default`(
        store: any FileSystemProviding & FileWriting, bundleID: String = "dev.aistra.macglanz"
    ) -> FileAgentApprovalBridge {
        let locations = defaultLocations(bundleID: bundleID)
        return FileAgentApprovalBridge(pendingURL: locations.pending, decisionsURL: locations.decisions, store: store)
    }

    public func publish(_ request: PendingAgentRequest?) throws {
        try store.createDirectory(at: pendingURL.deletingLastPathComponent())
        if let request {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try store.write(encoder.encode(request), to: pendingURL)
        } else {
            try? store.removeItem(at: pendingURL)
        }
    }

    public func pending() throws -> PendingAgentRequest? {
        guard let data = try? store.data(contentsOf: pendingURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(PendingAgentRequest.self, from: data)
    }

    public func decide(_ decision: AgentDecision) throws {
        // The file only needs the recent answers; old codes expire with their tokens anyway.
        let decisions = ([decision] + savedDecisions().filter { $0.code != decision.code })
            .sorted { $0.decidedAt > $1.decidedAt }
            .prefix(100)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try store.createDirectory(at: decisionsURL.deletingLastPathComponent())
        try store.write(encoder.encode(Array(decisions)), to: decisionsURL)
        if !decision.approved, (try? pending())?.code == decision.code {
            try? publish(nil)
        }
    }

    public func decision(for code: String) -> AgentDecision? {
        savedDecisions().first { $0.code == code }
    }

    /// Read from the file every time: the app or the CLI answers while the MCP server is running.
    private func savedDecisions() -> [AgentDecision] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? store.data(contentsOf: decisionsURL) else { return [] }
        return (try? decoder.decode([AgentDecision].self, from: data)) ?? []
    }
}
