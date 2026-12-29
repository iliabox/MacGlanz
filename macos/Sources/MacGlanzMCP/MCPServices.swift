// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Everything the tools work with, by topic; each tool keeps only its own part.
public struct MCPServices: Sendable {
    public let scanning: ScanningServices
    public let cleaning: CleaningToolServices
    public let approval: ApprovalServices
    public let mac: MacToolServices
    /// Every tool call is appended here with actor "mcp" (REQ-MCP-11).
    public let audit: any AuditLogging
    public let homeDirectory: URL
    public let clock: any Clock

    public init(
        scanning: ScanningServices, cleaning: CleaningToolServices, approval: ApprovalServices, mac: MacToolServices,
        audit: any AuditLogging, homeDirectory: URL, clock: any Clock = SystemClock()
    ) {
        self.scanning = scanning
        self.cleaning = cleaning
        self.approval = approval
        self.mac = mac
        self.audit = audit
        self.homeDirectory = homeDirectory
        self.clock = clock
    }
}

/// What the scans and the duplicate search use.
public struct ScanningServices: Sendable {
    public let modules: any ScanModuleProviding
    /// The rules the scans use (bundled and plugin rules), for the `rules` tool and for policy safety checks.
    public let rules: @Sendable () throws -> RuleSet
    public let duplicates: any DuplicateFinding
    /// A `scan` lists only this many items, the largest, so an agent can read the answer.
    public let maxItemsPerScan: Int

    public init(
        modules: any ScanModuleProviding,
        rules: @escaping @Sendable () throws -> RuleSet,
        duplicates: any DuplicateFinding,
        maxItemsPerScan: Int = 1_000
    ) {
        self.modules = modules
        self.rules = rules
        self.duplicates = duplicates
        self.maxItemsPerScan = maxItemsPerScan
    }
}

/// Cleaning and putting back.
public struct CleaningToolServices: Sendable {
    public let cleaner: any Cleaning
    public let history: any HistoryReading
    /// What the managed config allows a clean to do (SPEC-022 REQ-SEC-07).
    public let restrictions: CleanRestrictions
    /// Measures an item again right before a policy clean (SPEC-022 REQ-SEC-06); nil keeps the plan's sizes.
    public let diskIndex: (any DiskIndexing)?
    /// What runs now: a policy clean leaves the data of running programs alone (SPEC-013 §7); nil reads as unknown.
    public let activity: (any ActivityChecking)?
    /// REQ-MCP-12: a `clean` with more items is refused, so reports stay a readable size.
    public let maxItemsPerClean: Int

    public init(
        cleaner: any Cleaning,
        history: any HistoryReading,
        restrictions: CleanRestrictions = .none,
        diskIndex: (any DiskIndexing)? = nil,
        activity: (any ActivityChecking)? = nil,
        maxItemsPerClean: Int = 10_000
    ) {
        self.cleaner = cleaner
        self.history = history
        self.restrictions = restrictions
        self.diskIndex = diskIndex
        self.activity = activity
        self.maxItemsPerClean = maxItemsPerClean
    }
}

/// The human's side of a destructive call.
public struct ApprovalServices: Sendable {
    public let policies: any AgentPolicyReading
    public let approvals: any AgentApprovalBridging
    public let human: any HumanApprovalChecking

    public init(
        policies: any AgentPolicyReading,
        approvals: any AgentApprovalBridging,
        human: any HumanApprovalChecking
    ) {
        self.human = human
        self.policies = policies
        self.approvals = approvals
    }
}

/// What is read from this Mac.
public struct MacToolServices: Sendable {
    public let health: any HealthChecking
    public let apps: any AppIndexing
    public let leftovers: any LeftoverLocating

    public init(
        health: any HealthChecking,
        apps: any AppIndexing,
        leftovers: any LeftoverLocating
    ) {
        self.health = health
        self.apps = apps
        self.leftovers = leftovers
    }
}
