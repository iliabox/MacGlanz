// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Everything the MCP tools work with (SPEC-016 §6); the `macglanz-mcp` executable builds the
/// real implementations, tests inject fakes. The same engines as the GUI and the CLI —
/// zero duplicated logic.
public struct MCPServices: Sendable {
    public let modules: any ScanModuleProviding
    public let cleaner: any Cleaning
    public let history: any HistoryStore
    /// Every tool call is appended here with actor "mcp" (REQ-MCP-11).
    public let audit: any AuditLogging
    public let policies: any AgentPolicyStoring
    public let approvals: any AgentApprovalBridging
    /// The rules the scans use (bundled and plugin rules), for the `rules` tool and for policy safety checks.
    public let rules: @Sendable () throws -> RuleSet
    public let health: any HealthChecking
    public let duplicates: any DuplicateFinding
    public let apps: any AppIndexing
    public let leftovers: any LeftoverLocating
    public let homeDirectory: URL
    public let clock: any Clock
    /// REQ-MCP-12: a `clean` with more items is refused, so reports stay a readable size.
    public let maxItemsPerClean: Int
    /// A `scan` lists only this many items, the largest, so an agent can read the answer.
    public let maxItemsPerScan: Int
    /// What the managed config allows a clean to do (SPEC-022 REQ-SEC-07).
    public let restrictions: CleanRestrictions
    /// Measures an item again right before a policy clean (SPEC-022 REQ-SEC-06); nil keeps the plan's sizes.
    public let diskIndex: (any DiskIndexing)?

    public init(
        modules: any ScanModuleProviding,
        cleaner: any Cleaning,
        history: any HistoryStore,
        audit: any AuditLogging,
        policies: any AgentPolicyStoring,
        approvals: any AgentApprovalBridging,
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
        diskIndex: (any DiskIndexing)? = nil
    ) {
        self.modules = modules
        self.cleaner = cleaner
        self.history = history
        self.audit = audit
        self.policies = policies
        self.approvals = approvals
        self.rules = rules
        self.health = health
        self.duplicates = duplicates
        self.apps = apps
        self.leftovers = leftovers
        self.homeDirectory = homeDirectory
        self.clock = clock
        self.maxItemsPerClean = maxItemsPerClean
        self.maxItemsPerScan = maxItemsPerScan
        self.restrictions = restrictions
        self.diskIndex = diskIndex
    }
}
