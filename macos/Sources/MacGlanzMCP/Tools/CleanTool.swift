// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

final class CleanTool: MCPTool {
    static let declaration = ToolDeclaration(
        "clean", "Move the planned items to the Trash. Needs the confirmToken from plan_clean and "
    + "the humanCode MacGlanz shows once the human approves there, or a pre-authorized policyId. Engine safety always applies.",
    properties: ["confirmToken": ["type": "string"], "humanCode": ["type": "string"],
    "policyId": ["type": "string"], "maxBytes": ["type": "integer"]],
    required: ["confirmToken"]
    )

    private let cleaner: any Cleaning
    private let gate: ConfirmationGate
    private let restrictions: CleanRestrictions
    private let diskIndex: (any DiskIndexing)?
    private let rules: @Sendable () throws -> RuleSet
    private let activity: (any ActivityChecking)?
    private let audit: any AuditLogging
    private let clock: any Clock
    private let maxItems: Int
    /// Concurrent `clean` calls are serialized; the second gets BUSY (SPEC-016 §7).
    private let busy = Mutex(false)

    init(_ context: ToolContext) {
        cleaner = context.services.cleaning.cleaner
        gate = context.gate
        restrictions = context.services.cleaning.restrictions
        diskIndex = context.services.cleaning.diskIndex
        rules = context.services.scanning.rules
        activity = context.services.cleaning.activity
        audit = context.services.audit
        clock = context.services.clock
        maxItems = context.services.cleaning.maxItemsPerClean
    }

    func run(_ arguments: ToolArguments) async throws -> String {
        // SPEC-022 REQ-SEC-07: before the token is used, so it stays valid once the admin allows more.
        if restrictions.forceDryRun {
            throw MCPError("MANAGED_DRY_RUN", "Your organization allows only dry runs on this Mac; nothing was moved.")
        }
        guard let token = try arguments.string("confirmToken") else {
            throw MCPError("CONFIRMATION_REQUIRED", "Run plan_clean first and pass its confirmToken.", code: JSONRPC.invalidParams)
        }
        guard let pending = gate.confirmations.pending(for: token) else {
            throw MCPError("CONFIRMATION_REQUIRED", "Unknown or expired confirmToken; run plan_clean again.")
        }
        guard pending.kind == .clean, let items = pending.items else {
            throw MCPError("CONFIRMATION_REQUIRED", "That confirmToken is not for a clean plan.")
        }
        let planHash = ConfirmationService.planHash(of: items)
        let policy = try await gate.authorize(
            pending, actionHash: planHash, humanCode: arguments.string("humanCode"), policyID: arguments.string("policyId")
        )
        let authorized: [ScanItem]
        var skipped: [ScanItem] = []
        if let policy {
            // Trust tier 3 (REQ-MCP-13): safe rules only, within the policy cap (and maxBytes).
            let cap = restrictions.cap(min(policy.capBytes, try arguments.int64("maxBytes") ?? policy.capBytes))
            let measure = diskIndex.map { index in { (item: ScanItem) in index.measure(of: item.path) } }
            let conditions = AutoCleanConditions(activity: activity, index: diskIndex, now: clock.now())
            let selection = AutoCleanPolicy(capBytes: cap).select(items, rules: try rules(), conditions: conditions, measure: measure)
            authorized = selection.toClean
            // A program started while sizes were measured: the Cleaner records these as skipped.
            skipped = selection.startedInUse.map { $0.skipped(as: .inUse) }
        } else {
            authorized = items
        }
        guard authorized.count <= maxItems else {
            throw MCPError("TOO_MANY_ITEMS", "The clean would move \(authorized.count) items; narrow the plan.")
        }
        let operation = try await runClean(authorized + skipped)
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
        for await event in cleaner.clean(items, confirmed: true, dryRun: false, actor: .mcp) {
            if case .finished(let operation, _) = event { finished = operation }
        }
        guard let finished else { throw MCPError("CLEAN_FAILED", "The clean stopped before it finished.") }
        audit.append(AuditEvent(
            time: clock.now(), type: .cleanFinished, actor: .mcp,
            details: ["tool": "clean", "operation": finished.id.uuidString, "moved": "\(finished.movedResults.count)"]
        ))
        return finished
    }
}

private extension ScanItem {
    /// The same item, marked so that the Cleaner leaves it and says why.
    func skipped(as reason: SkipReason) -> ScanItem {
        ScanItem(
            id: id, path: path, size: size, category: category, ruleID: ruleID, discoveredAt: discoveredAt,
            modifiedAt: modifiedAt, skipReason: reason, fileID: fileID, diskSize: diskSize
        )
    }
}
