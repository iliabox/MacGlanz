// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzMCP
import MacGlanzRuntime
import MacGlanzSystem

/// The `macglanz-mcp` composition root (SPEC-016 §6): the same `Engine` as the app and the CLI.
/// stdio only: no network listener, no credentials (REQ-MCP-02).
func makeServices() -> MCPServices {
    let engine = Engine(environment: RuntimeEnvironment(homeDirectory: FileManager.default.homeDirectoryForCurrentUser))
    // SPEC-020: stdout belongs to the protocol.
    if let warning = engine.managedWarning {
        FileHandle.standardError.write(Data("macglanz-mcp: warning: \(warning)\n".utf8))
    }
    return MCPServices(
        scanning: .init(
            modules: engine.catalog,
            // The same rules as the scans, or a policy would judge an item by another rule's safety (SPEC-019).
            rules: { engine.smartScanRules() },
            duplicates: engine.duplicateFinder
        ),
        cleaning: .init(
            cleaner: engine.cleaner, history: engine.history, restrictions: engine.restrictions, diskIndex: engine.diskIndex,
            activity: SystemActivity()
        ),
        approval: .init(policies: engine.policies, approvals: engine.approvals, human: AppApprovalClient.live()),
        mac: .init(
            health: HealthChecker(readings: SystemReadings()), apps: engine.appIndex, leftovers: engine.leftoverLocator
        ),
        audit: engine.audit,
        homeDirectory: engine.homeDirectory
    )
}

let server = MCPServer(services: makeServices())
try await server.loop(transport: StdioMCPTransport())
