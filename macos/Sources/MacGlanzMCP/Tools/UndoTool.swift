// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

struct UndoTool: MCPTool {
    static let declaration = ToolDeclaration(
        "undo", "Put back what a clean operation moved to the Trash. First call returns a "
    + "confirmToken and asks the human in MacGlanz; call again with it and the humanCode shown after they approve (or policyId).",
    properties: ["operationID": ["type": "string"], "confirmToken": ["type": "string"],
    "humanCode": ["type": "string"], "policyId": ["type": "string"]],
    required: ["operationID"]
    )

    private let cleaner: any Cleaning
    private let history: any HistoryReading
    private let gate: ConfirmationGate
    private let audit: any AuditLogging
    private let homeDirectory: URL
    private let clock: any Clock

    init(_ context: ToolContext) {
        cleaner = context.services.cleaning.cleaner
        history = context.services.cleaning.history
        gate = context.gate
        audit = context.services.audit
        homeDirectory = context.services.homeDirectory
        clock = context.services.clock
    }

    func run(_ arguments: ToolArguments) async throws -> String {
        guard let operationIDText = try arguments.string("operationID"),
              let operationID = UUID(uuidString: operationIDText) else {
            throw MCPError("INVALID_PARAMS", "undo needs an operationID (see the history tool).", code: JSONRPC.invalidParams)
        }
        let found = try? history.operation(id: operationID)
        guard let operation = found else {
            throw MCPError("NOT_FOUND", "Operation \(operationIDText) is not in the history.")
        }
        guard operation.isUndoable else {
            throw MCPError("NOT_UNDOABLE", "Operation \(operationIDText) was undone already or moved nothing.")
        }
        let actionHash = "undo:\(operationID.uuidString)"
        guard let token = try arguments.string("confirmToken") else {
            // First call: publish the request and hand out a token; the human approves in MacGlanz.
            let issued = gate.confirmations.issue(kind: .undo, actionHash: actionHash, operationID: operationID)
            let code = gate.confirmations.pending(for: issued.token)?.code ?? ""
            try? gate.publish(PendingAgentRequest(
                code: code, action: .undo,
                summary: "Put back what operation \(operationIDText) moved to the Trash?",
                itemCount: operation.movedResults.count, totalBytes: operation.freedBytes,
                locations: AgentRequestLocation.places(
                    of: operation.movedResults.map { ($0.originalPath, $0.size) }, homeDirectory: homeDirectory
                ),
                operationID: operationIDText, requestedAt: clock.now()
            ), token: issued.token)
            let payload: [String: JSONValue] = [
                "confirmToken": .string(issued.token),
                "needsApproval": true,
                "note": .string("The human presses Approve in the MacGlanz app and types the code it then shows (GLZ-XXXX) "
                    + "in the chat; call undo again with the confirmToken and that code as humanCode.")
            ]
            return (try? MCPJSON.encode(JSONValue.object(payload))) ?? "{}"
        }
        guard let pending = gate.confirmations.pending(for: token), pending.kind == .undo else {
            throw MCPError("CONFIRMATION_REQUIRED", "Unknown or expired confirmToken; call undo without one to get a new approval.")
        }
        _ = try await gate.authorize(
            pending, actionHash: actionHash, humanCode: arguments.string("humanCode"), policyID: arguments.string("policyId")
        )
        let results = await cleaner.undo(operation)
        audit.append(AuditEvent(
            time: clock.now(), type: .undo, actor: .mcp,
            details: ["tool": "undo", "operation": operationID.uuidString, "restored": "\(results.filter { $0.restoredURL != nil }.count)"]
        ))
        return try MCPJSON.encode(results)
    }
}
