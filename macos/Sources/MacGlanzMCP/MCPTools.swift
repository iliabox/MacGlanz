// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import Synchronization

/// JSON as the MCP tools return it: ISO 8601 dates, sorted keys.
enum MCPJSON {
    static func encode(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(bytes: try encoder.encode(value), encoding: .utf8) ?? ""
    }
}

/// The tool handlers (SPEC-016 §6 `ToolRouter`): read-only tools run freely; destructive ones go
/// through the `ConfirmationService` or a pre-authorized `AgentPolicy`, always with actor "mcp".
public final class ToolRouter: Sendable {
    public let services: MCPServices
    public let confirmations: ConfirmationService
    /// Concurrent `clean` calls are serialized; the second gets BUSY (SPEC-016 §7).
    private let busy: Mutex<Bool>

    public init(services: MCPServices, confirmations: ConfirmationService) {
        self.services = services
        self.confirmations = confirmations
        busy = Mutex(false)
    }

    /// name → handler. Every handler returns the text content of the tool result.
    public func call(_ name: String, _ arguments: [String: JSONValue]) async throws -> String {
        services.audit.append(AuditEvent(
            time: services.clock.now(), type: .mcpToolCall, actor: .mcp,
            details: ["tool": name]
        ))
        switch name {
        case "scan": return try await scan(arguments)
        case "health": return try health()
        case "duplicates": return try await duplicates(arguments)
        case "apps": return try apps()
        case "leftovers": return try leftovers(arguments)
        case "rules": return try rules()
        case "history": return try history()
        case "plan_clean": return try await planClean(arguments)
        case "clean": return try await clean(arguments)
        case "undo": return try await undo(arguments)
        default: throw MCPError("UNKNOWN_TOOL", "No tool named '\(name)'.", code: JSONRPC.methodNotFound)
        }
    }

    // MARK: Read-only tools (no approval, REQ-MCP-03)

    private func scan(_ arguments: [String: JSONValue]) async throws -> String {
        let modules = try stringArray(arguments, "modules") ?? services.modules.moduleNames
        let roots = try stringArray(arguments, "roots")?.map { URL(filePath: $0, directoryHint: .isDirectory) } ?? []
        let minSize = try int64(arguments, "minSize") ?? 0
        let report = try await runScan(modules: modules, roots: roots, minSize: minSize)
        guard report.items.count <= services.maxItemsPerClean else {
            throw MCPError("TOO_MANY_ITEMS", "The scan found \(report.items.count) items; narrow the modules or roots.")
        }
        return try MCPJSON.encode(report)
    }

    private func runScan(modules: [String], roots: [URL], minSize: Int64) async throws -> ScanReport {
        var reports: [ScanReport] = []
        for module in modules {
            guard let scanner = try services.modules.scanner(for: module, root: roots.first) else {
                throw MCPError("UNKNOWN_MODULE",
                               "Unknown module '\(module)'. Modules: \(services.modules.moduleNames.joined(separator: ", ")).",
                               code: JSONRPC.invalidParams)
            }
            let context = ScanContext(roots: roots, minSize: minSize, trigger: .automatic)
            reports.append(await scanner.scan(context))
        }
        return ScanEngine.merge(reports)
    }

    private func health() throws -> String {
        let status = services.health.status()
        var payload: [String: JSONValue] = ["osVersion": .string(status.osVersion)]
        if let disk = status.disk {
            payload["disk"] = ["totalBytes": .int(disk.total), "availableBytes": .int(disk.available)]
        }
        if let memory = status.memory {
            payload["memory"] = [
                "totalBytes": .int(memory.total), "usedBytes": .int(memory.used),
                "pressure": .string("\(memory.pressure)")
            ]
        }
        if let battery = status.battery {
            var batteryDict: [String: JSONValue] = [
                "chargePercent": .int(Int64(battery.chargePercent)), "isCharging": .bool(battery.isCharging)
            ]
            if let cycleCount = battery.cycleCount { batteryDict["cycleCount"] = .int(Int64(cycleCount)) }
            if let healthPercent = battery.healthPercent { batteryDict["healthPercent"] = .int(Int64(healthPercent)) }
            payload["battery"] = .object(batteryDict)
        }
        return (try? MCPJSON.encode(JSONValue.object(payload))) ?? "{}"
    }

    private func duplicates(_ arguments: [String: JSONValue]) async throws -> String {
        let minSize = try int64(arguments, "minSize") ?? 0
        let context = ScanContext(roots: [services.homeDirectory], minSize: minSize, trigger: .automatic)
        let result = await services.duplicates.findDuplicates(context) { _ in }
        let groups: [JSONValue] = result.groups.map { group in
            [
                "hash": .string(group.hash), "size": .int(group.size),
                "original": .string(PathMath.path(of: group.original)),
                "copies": .array(group.copies.map { .string(PathMath.path(of: $0)) })
            ]
        }
        let payload: [String: JSONValue] = [
            "groups": .array(groups),
            "warnings": .array(result.warnings.map { .string($0) })
        ]
        return (try? MCPJSON.encode(JSONValue.object(payload))) ?? "{}"
    }

    private func apps() throws -> String {
        try MCPJSON.encode(services.apps.allApps())
    }

    private func leftovers(_ arguments: [String: JSONValue]) throws -> String {
        guard let bundleID = try string(arguments, "bundleID") else {
            throw MCPError("INVALID_PARAMS", "leftovers needs a bundleID.", code: JSONRPC.invalidParams)
        }
        guard let app = services.apps.allApps().first(where: { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }) else {
            throw MCPError("APP_NOT_FOUND", "No app with bundle id '\(bundleID)'.", code: JSONRPC.invalidParams)
        }
        let found: [JSONValue] = services.leftovers.leftovers(for: app).map { leftover in
            ["path": .string(PathMath.path(of: leftover.path)), "size": .int(leftover.size)]
        }
        let payload: [String: JSONValue] = ["bundleID": .string(app.bundleID), "leftovers": .array(found)]
        return (try? MCPJSON.encode(JSONValue.object(payload))) ?? "{}"
    }

    private func rules() throws -> String {
        let ruleSet = try services.rules()
        let payload: [JSONValue] = ruleSet.all.map { rule in
            [
                "id": .string(rule.id), "summary": .string(rule.summary),
                "safety": .string(rule.safety.rawValue), "source": .string(rule.source)
            ]
        }
        return (try? MCPJSON.encode(JSONValue.array(payload))) ?? "[]"
    }

    private func history() throws -> String {
        try MCPJSON.encode(services.history.operations().sorted { $0.startedAt > $1.startedAt })
    }

    // MARK: Destructive tools (REQ-MCP-04/05/06/07/13)

    /// Always a dry-run (REQ-MCP-05): scans, binds a token to the exact item list and publishes the
    /// human code on the user's screen (MacGlanz menu bar / `macglanz-cli approve`). Never moves anything.
    private func planClean(_ arguments: [String: JSONValue]) async throws -> String {
        let modules = try stringArray(arguments, "modules") ?? services.modules.moduleNames
        let roots = try stringArray(arguments, "roots")?.map { URL(filePath: $0, directoryHint: .isDirectory) } ?? []
        let minSize = try int64(arguments, "minSize") ?? 0
        let report = try await runScan(modules: modules, roots: roots, minSize: minSize)
        guard report.items.count <= services.maxItemsPerClean else {
            throw MCPError("TOO_MANY_ITEMS", "The plan would list \(report.items.count) items; narrow the modules or roots.")
        }
        let planHash = ConfirmationService.planHash(of: report.items)
        let issued = confirmations.issue(kind: .clean, actionHash: planHash, items: report.items)
        let code = confirmations.pending(for: issued.token)?.code ?? ""
        try? services.approvals.publish(PendingAgentRequest(
            code: code, action: .clean,
            summary: "Move \(report.items.count) item(s) (\(report.totalBytes) bytes) to the Trash?",
            itemCount: report.items.count, totalBytes: report.totalBytes, requestedAt: services.clock.now()
        ))
        let payload: [String: JSONValue] = [
            "items": .array(report.items.map { item -> JSONValue in
                var itemDict: [String: JSONValue] = [
                    "path": .string(PathMath.path(of: item.path)), "size": .int(item.size),
                    "category": .string(item.category.rawValue)
                ]
                if let ruleID = item.ruleID { itemDict["ruleID"] = .string(ruleID) }
                return .object(itemDict)
            }),
            "totalBytes": .int(report.totalBytes),
            "confirmToken": .string(issued.token),
            "expiresAt": .string(ISO8601DateFormatter().string(from: issued.expiresAt)),
            "note": .string("A short code (GLZ-XXXX) is shown in the MacGlanz app; the human types it in the chat "
                + "and the agent passes it as humanCode.")
        ]
        return (try? MCPJSON.encode(JSONValue.object(payload))) ?? "{}"
    }

    private func clean(_ arguments: [String: JSONValue]) async throws -> String {
        guard let token = try string(arguments, "confirmToken") else {
            throw MCPError("CONFIRMATION_REQUIRED", "Run plan_clean first and pass its confirmToken.", code: JSONRPC.invalidParams)
        }
        guard let pending = confirmations.pending(for: token) else {
            throw MCPError("CONFIRMATION_REQUIRED", "Unknown or expired confirmToken; run plan_clean again.")
        }
        guard pending.kind == .clean, let items = pending.items else {
            throw MCPError("CONFIRMATION_REQUIRED", "That confirmToken is not for a clean plan.")
        }
        let planHash = ConfirmationService.planHash(of: items)
        let cancelled = services.approvals.decision(for: pending.code)?.approved == false
        let authorized: [ScanItem]
        let policyID = try string(arguments, "policyId")
        let policy = policyID.flatMap { UUID(uuidString: $0) }.flatMap { try? services.policies.activePolicy(id: $0) }
        if let policy {
            // Trust tier 3 (REQ-MCP-13): safe rules only, within the policy cap (and maxBytes).
            let cap = min(policy.capBytes, try int64(arguments, "maxBytes") ?? policy.capBytes)
            let selection = AutoCleanPolicy(capBytes: cap).select(items, rules: try services.rules())
            authorized = selection.toClean
        } else {
            guard let humanCode = try string(arguments, "humanCode"),
                  confirmations.verifyAndConsume(token: token, actionHash: planHash, humanCode: humanCode, cancelled: cancelled)
            else {
                throw MCPError("CONFIRMATION_REQUIRED", "A valid humanCode from the MacGlanz app is required (or a policyId).")
            }
            authorized = items
        }
        guard authorized.count <= services.maxItemsPerClean else {
            throw MCPError("TOO_MANY_ITEMS", "The clean would move \(authorized.count) items; narrow the plan.")
        }
        let operation = try await runClean(authorized)
        try? services.approvals.publish(nil)
        return try MCPJSON.encode(operation)
    }

    private func runClean(_ items: [ScanItem]) async throws -> CleanOperation {
        try busy.withLock { busy in
            guard !busy else {
                throw MCPError("BUSY", "Another clean is running; try again when it finishes.")
            }
            busy = true
        }
        defer { busy.withLock { $0 = false } }
        var finished: CleanOperation?
        for await event in services.cleaner.clean(items, confirmed: true, dryRun: false, actor: .mcp) {
            if case .finished(let operation, _) = event { finished = operation }
        }
        guard let finished else { throw MCPError("CLEAN_FAILED", "The clean stopped before it finished.") }
        services.audit.append(AuditEvent(
            time: services.clock.now(), type: .cleanFinished, actor: .mcp,
            details: ["tool": "clean", "operation": finished.id.uuidString, "moved": "\(finished.movedResults.count)"]
        ))
        return finished
    }

    private func undo(_ arguments: [String: JSONValue]) async throws -> String {
        guard let operationIDText = try string(arguments, "operationID"),
              let operationID = UUID(uuidString: operationIDText) else {
            throw MCPError("INVALID_PARAMS", "undo needs an operationID (see the history tool).", code: JSONRPC.invalidParams)
        }
        let found = try? services.history.operation(id: operationID)
        guard let operation = found else {
            throw MCPError("NOT_FOUND", "Operation \(operationIDText) is not in the history.")
        }
        guard operation.isUndoable else {
            throw MCPError("NOT_UNDOABLE", "Operation \(operationIDText) was undone already or moved nothing.")
        }
        let actionHash = "undo:\(operationID.uuidString)"
        guard let token = try string(arguments, "confirmToken") else {
            // First call: publish the request and hand out a token; the human approves in MacGlanz.
            let issued = confirmations.issue(kind: .undo, actionHash: actionHash, operationID: operationID)
            let code = confirmations.pending(for: issued.token)?.code ?? ""
            try? services.approvals.publish(PendingAgentRequest(
                code: code, action: .undo,
                summary: "Put back what operation \(operationIDText) moved to the Trash?",
                itemCount: operation.movedResults.count, totalBytes: operation.freedBytes,
                operationID: operationIDText, requestedAt: services.clock.now()
            ))
            let payload: [String: JSONValue] = [
                "confirmToken": .string(issued.token),
                "needsApproval": true,
                "note": .string("A short code (GLZ-XXXX) is shown in the MacGlanz app; call undo again with confirmToken + humanCode.")
            ]
            return (try? MCPJSON.encode(JSONValue.object(payload))) ?? "{}"
        }
        guard let pending = confirmations.pending(for: token), pending.kind == .undo else {
            throw MCPError("CONFIRMATION_REQUIRED", "Unknown or expired confirmToken; call undo without one to get a new approval.")
        }
        let cancelled = services.approvals.decision(for: pending.code)?.approved == false
        let policyID = try string(arguments, "policyId")
        let policy = policyID.flatMap { UUID(uuidString: $0) }.flatMap { try? services.policies.activePolicy(id: $0) }
        let authorizedByPolicy = policy != nil
        if !authorizedByPolicy {
            guard let humanCode = try string(arguments, "humanCode"),
                  confirmations.verifyAndConsume(token: token, actionHash: actionHash, humanCode: humanCode, cancelled: cancelled)
            else {
                throw MCPError("CONFIRMATION_REQUIRED", "A valid humanCode from the MacGlanz app is required (or a policyId).")
            }
        }
        let results = await services.cleaner.undo(operation)
        services.audit.append(AuditEvent(
            time: services.clock.now(), type: .undo, actor: .mcp,
            details: ["tool": "undo", "operation": operationID.uuidString, "restored": "\(results.filter { $0.restoredURL != nil }.count)"]
        ))
        try? services.approvals.publish(nil)
        return try MCPJSON.encode(results)
    }

    // MARK: Argument helpers (REQ-MCP-10: malformed input is an error, never a partial action)

    private func string(_ arguments: [String: JSONValue], _ key: String) throws -> String? {
        guard let value = arguments[key] else { return nil }
        guard let text = value.stringValue else {
            throw MCPError("INVALID_PARAMS", "'\(key)' must be a string.", code: JSONRPC.invalidParams)
        }
        return text
    }

    private func stringArray(_ arguments: [String: JSONValue], _ key: String) throws -> [String]? {
        guard let value = arguments[key] else { return nil }
        guard let array = value.arrayValue, array.allSatisfy({ $0.stringValue != nil }) else {
            throw MCPError("INVALID_PARAMS", "'\(key)' must be an array of strings.", code: JSONRPC.invalidParams)
        }
        return array.compactMap { $0.stringValue }
    }

    private func int64(_ arguments: [String: JSONValue], _ key: String) throws -> Int64? {
        guard let value = arguments[key] else { return nil }
        guard let number = value.intValue else {
            throw MCPError("INVALID_PARAMS", "'\(key)' must be a number.", code: JSONRPC.invalidParams)
        }
        return number
    }
}
