// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore

/// What `tools/list` says about a tool.
struct ToolDeclaration: Sendable {
    let name: String
    let description: String
    let properties: [String: JSONValue]
    let required: [String]

    init(_ name: String, _ description: String, properties: [String: JSONValue] = [:], required: [String] = []) {
        self.name = name
        self.description = description
        self.properties = properties
        self.required = required
    }

    var catalogEntry: [String: JSONValue] {
        var schema: [String: JSONValue] = ["type": "object", "properties": .object(properties)]
        if !required.isEmpty { schema["required"] = .array(required.map { .string($0) }) }
        return ["name": .string(name), "description": .string(description), "inputSchema": .object(schema)]
    }
}

/// The folders a scan or a plan may be narrowed to.
let rootsSchema: JSONValue = [
    "type": "array", "items": ["type": "string"],
    "description": .string("Full paths of folders to look in instead of the home folder. For junk each one is treated as a "
        + "home folder; the system's own temporary folders are scanned whatever is given here.")
]

/// What tools are built from; each keeps only its own part.
struct ToolContext: Sendable {
    let services: MCPServices
    let gate: ConfirmationGate
}

/// One MCP tool (SPEC-016 §6): its declaration and what it does, in one place (SPEC-024 REQ-SOL-08).
protocol MCPTool: Sendable {
    static var declaration: ToolDeclaration { get }
    init(_ context: ToolContext)
    /// The text content of the tool result.
    func run(_ arguments: ToolArguments) async throws -> String
}

/// The one list behind `tools/list` and `tools/call`.
enum MCPToolList {
    static let all: [any MCPTool.Type] = [
        ScanTool.self, HealthTool.self, DuplicatesTool.self, AppsTool.self, LeftoversTool.self, RulesTool.self, HistoryTool.self,
        PlanCleanTool.self, CleanTool.self, UndoTool.self
    ]
}
