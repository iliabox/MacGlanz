// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

// Read-only tools: no approval (REQ-MCP-03).

struct ScanTool: MCPTool {
    static let declaration = ToolDeclaration(
        "scan", "Read-only scan of the modules junk, large-old-files, tmp (default: all). "
    + "Returns the totals by category and the 1,000 largest items.",
    properties: ["modules": ["type": "array", "items": ["type": "string"]],
    "roots": rootsSchema,
    "minSize": ["type": "integer"]]
    )

    private let scans: ModuleScan
    private let homeDirectory: URL
    private let limit: Int

    init(_ context: ToolContext) {
        scans = ModuleScan(modules: context.services.scanning.modules)
        homeDirectory = context.services.homeDirectory
        limit = context.services.scanning.maxItemsPerScan
    }

    func run(_ arguments: ToolArguments) async throws -> String {
        let modules = try arguments.stringArray("modules") ?? scans.modules.defaultScanModules
        let roots = try arguments.folders("roots", homeDirectory: homeDirectory)
        let minSize = try arguments.int64("minSize") ?? 0
        let report = try await scans.run(names: modules, roots: roots, minSize: minSize)
        return try MCPJSON.encode(ScanAnswer(report, limit: limit))
    }
}

struct HealthTool: MCPTool {
    static let declaration = ToolDeclaration(
        "health", "Mac health: OS version, disk, memory, battery. Read-only."
    )

    private let health: any HealthChecking

    init(_ context: ToolContext) {
        health = context.services.mac.health
    }

    func run(_ arguments: ToolArguments) async throws -> String {
        let status = health.status()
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
}

struct DuplicatesTool: MCPTool {
    static let declaration = ToolDeclaration(
        "duplicates", "Find duplicate files. Read-only.",
    properties: ["minSize": ["type": "integer"]]
    )

    private let finder: any DuplicateFinding
    private let homeDirectory: URL

    init(_ context: ToolContext) {
        finder = context.services.scanning.duplicates
        homeDirectory = context.services.homeDirectory
    }

    func run(_ arguments: ToolArguments) async throws -> String {
        let minSize = try arguments.int64("minSize") ?? 0
        let context = ScanContext(roots: [homeDirectory], minSize: minSize, trigger: .automatic)
        let result = await finder.findDuplicates(context) { _ in }
        let groups: [JSONValue] = result.groups.map { group in
            [
                "hash": .string(group.hash), "size": .int(group.size),
                "reclaimableBytes": .int(group.reclaimableBytes),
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
}

struct AppsTool: MCPTool {
    static let declaration = ToolDeclaration(
        "apps", "List installed apps. Read-only."
    )

    private let apps: any AppIndexing

    init(_ context: ToolContext) {
        apps = context.services.mac.apps
    }

    func run(_ arguments: ToolArguments) async throws -> String {
        try MCPJSON.encode(apps.allApps())
    }
}

struct LeftoversTool: MCPTool {
    static let declaration = ToolDeclaration(
        "leftovers", "List the files an installed app left in ~/Library. Read-only.",
    properties: ["bundleID": ["type": "string"]], required: ["bundleID"]
    )

    private let apps: any AppIndexing
    private let locator: any LeftoverLocating

    init(_ context: ToolContext) {
        apps = context.services.mac.apps
        locator = context.services.mac.leftovers
    }

    func run(_ arguments: ToolArguments) async throws -> String {
        guard let bundleID = try arguments.string("bundleID") else {
            throw MCPError("INVALID_PARAMS", "leftovers needs a bundleID.", code: JSONRPC.invalidParams)
        }
        guard let app = apps.allApps().first(where: { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }) else {
            throw MCPError("APP_NOT_FOUND", "No app with bundle id '\(bundleID)'.", code: JSONRPC.invalidParams)
        }
        let found: [JSONValue] = locator.leftovers(for: app).map { leftover in
            [
                "path": .string(PathMath.path(of: leftover.path)), "size": .int(leftover.size),
                "freeableSize": .int(leftover.freeableSize)
            ]
        }
        let payload: [String: JSONValue] = ["bundleID": .string(app.bundleID), "leftovers": .array(found)]
        return (try? MCPJSON.encode(JSONValue.object(payload))) ?? "{}"
    }
}

struct RulesTool: MCPTool {
    static let declaration = ToolDeclaration(
        "rules", "List the cleaning rules, bundled and added (id, summary, safety). Read-only."
    )

    private let rules: @Sendable () throws -> RuleSet

    init(_ context: ToolContext) {
        rules = context.services.scanning.rules
    }

    func run(_ arguments: ToolArguments) async throws -> String {
        let ruleSet = try rules()
        let payload: [JSONValue] = ruleSet.all.map { rule in
            [
                "id": .string(rule.id), "summary": .string(rule.summary),
                "safety": .string(rule.safety.rawValue), "source": .string(rule.source)
            ]
        }
        return (try? MCPJSON.encode(JSONValue.array(payload))) ?? "[]"
    }
}

struct HistoryTool: MCPTool {
    static let declaration = ToolDeclaration(
        "history", "List past clean operations, newest first. Read-only."
    )

    private let history: any HistoryReading

    init(_ context: ToolContext) {
        history = context.services.cleaning.history
    }

    func run(_ arguments: ToolArguments) async throws -> String {
        try MCPJSON.encode(history.operations().sorted { $0.startedAt > $1.startedAt })
    }
}
