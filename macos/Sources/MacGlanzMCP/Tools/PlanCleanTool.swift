// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Always a dry-run (REQ-MCP-05): scans, binds a token to the exact item list and publishes the
/// human code on the user's screen (MacGlanz menu bar, after Approve). Never moves anything.
struct PlanCleanTool: MCPTool {
    static let declaration = ToolDeclaration(
        "plan_clean", "Dry-run: scan and return the exact item list plus a one-time confirmToken. "
    + "Default module: junk. tmp lists thousands of temporary files; "
    + "large-old-files lists the human's own files; name them only if they asked for that. "
    + "MacGlanz asks the human to approve and then shows them a code (GLZ-XXXX); nothing is moved.",
    properties: ["modules": ["type": "array", "items": ["type": "string"]],
    "roots": rootsSchema,
    "minSize": ["type": "integer"]]
    )

    private let scans: ModuleScan
    private let gate: ConfirmationGate
    private let homeDirectory: URL
    private let clock: any Clock
    private let maxItems: Int

    init(_ context: ToolContext) {
        scans = ModuleScan(modules: context.services.scanning.modules)
        gate = context.gate
        homeDirectory = context.services.homeDirectory
        clock = context.services.clock
        maxItems = context.services.cleaning.maxItemsPerClean
    }

    func run(_ arguments: ToolArguments) async throws -> String {
        let modules = try arguments.stringArray("modules") ?? scans.modules.defaultPlanModules
        let roots = try arguments.folders("roots", homeDirectory: homeDirectory)
        let minSize = try arguments.int64("minSize") ?? 0
        let report = try await scans.run(names: modules, roots: roots, minSize: minSize)
        // Files the scan found in use or just changed are never moved, so the human is not asked about them.
        let items = report.items.filter { $0.skipReason == nil }
        let totalBytes = items.reduce(Int64(0)) { $0 + $1.size }
        guard items.count <= maxItems else {
            throw MCPError("TOO_MANY_ITEMS", "The plan would list \(items.count) items; narrow the modules or roots.")
        }
        let planHash = ConfirmationService.planHash(of: items)
        let issued = gate.confirmations.issue(kind: .clean, actionHash: planHash, items: items)
        let code = gate.confirmations.pending(for: issued.token)?.code ?? ""
        try? gate.publish(PendingAgentRequest(
            code: code, action: .clean,
            summary: "Move \(items.count) item(s) (\(totalBytes) bytes) to the Trash?",
            itemCount: items.count, totalBytes: totalBytes,
            locations: AgentRequestLocation.places(
                of: items.map { ($0.path, $0.size) }, homeDirectory: homeDirectory
            ),
            requestedAt: clock.now()
        ), token: issued.token)
        let payload: [String: JSONValue] = [
            "items": .array(items.map { item -> JSONValue in
                var itemDict: [String: JSONValue] = [
                    "path": .string(PathMath.path(of: item.path)), "size": .int(item.size),
                    "category": .string(item.category.rawValue)
                ]
                if let ruleID = item.ruleID { itemDict["ruleID"] = .string(ruleID) }
                return .object(itemDict)
            }),
            "totalBytes": .int(totalBytes),
            "confirmToken": .string(issued.token),
            "expiresAt": .string(ISO8601DateFormatter().string(from: issued.expiresAt)),
            "note": .string("The human presses Approve in the MacGlanz app and types the code it then shows (GLZ-XXXX) "
                + "in the chat; call clean with the confirmToken and that code as humanCode.")
        ]
        return (try? MCPJSON.encode(JSONValue.object(payload))) ?? "{}"
    }
}
