// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzMCP

/// Lets a test name the parts in one list.
extension MCPServices {
    init(
        modules: any ScanModuleProviding,
        cleaner: any Cleaning,
        history: any HistoryStore,
        audit: any AuditLogging,
        policies: any AgentPolicyStoring,
        approvals: any AgentApprovalBridging,
        human: any HumanApprovalChecking,
        rules: @escaping @Sendable () throws -> RuleSet,
        health: any HealthChecking,
        duplicates: any DuplicateFinding,
        apps: any AppIndexing,
        leftovers: any LeftoverLocating,
        homeDirectory: URL,
        clock: any Clock = SystemClock(),
        maxItemsPerClean: Int = 10_000,
        maxItemsPerScan: Int = 1_000,
        restrictions: CleanRestrictions = .none,
        diskIndex: (any DiskIndexing)? = nil,
        activity: (any ActivityChecking)? = nil
    ) {
        self.init(
            scanning: .init(
                modules: modules, rules: rules, duplicates: duplicates, maxItemsPerScan: maxItemsPerScan
            ),
            cleaning: .init(
                cleaner: cleaner, history: history, restrictions: restrictions, diskIndex: diskIndex, activity: activity,
                maxItemsPerClean: maxItemsPerClean
            ),
            approval: .init(
                policies: policies, approvals: approvals, human: human
            ),
            mac: .init(
                health: health, apps: apps, leftovers: leftovers
            ),
            audit: audit, homeDirectory: homeDirectory, clock: clock
        )
    }
}
