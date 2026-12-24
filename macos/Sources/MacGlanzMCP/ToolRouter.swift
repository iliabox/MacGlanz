// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

enum MCPJSON {
    static func encode(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(bytes: try encoder.encode(value), encoding: .utf8) ?? ""
    }
}

/// Finds the tool a call names and records the call. Read-only tools run freely; destructive ones
/// go through the `ConfirmationGate`.
public struct ToolRouter: Sendable {
    private let tools: [String: any MCPTool]
    private let audit: any AuditLogging
    private let clock: any Clock

    public init(services: MCPServices, confirmations: ConfirmationService) {
        let context = ToolContext(services: services, gate: ConfirmationGate(
            confirmations: confirmations, policies: services.approval.policies, approvals: services.approval.approvals,
            human: services.approval.human
        ))
        tools = Dictionary(uniqueKeysWithValues: MCPToolList.all.map { ($0.declaration.name, $0.init(context)) })
        audit = services.audit
        clock = services.clock
    }

    /// name → handler. Returns the text content of the tool result.
    public func call(_ name: String, _ arguments: [String: JSONValue]) async throws -> String {
        audit.append(AuditEvent(time: clock.now(), type: .mcpToolCall, actor: .mcp, details: ["tool": name]))
        guard let tool = tools[name] else {
            throw MCPError("UNKNOWN_TOOL", "No tool named '\(name)'.", code: JSONRPC.methodNotFound)
        }
        return try await tool.run(ToolArguments(arguments))
    }
}
