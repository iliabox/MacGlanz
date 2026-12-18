// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// What the admin's managed config (SPEC-020) allows a clean to do, enforced where files move
/// (SPEC-022 REQ-SEC-07): in the Cleaner, the CLI, the MCP server and the schedule alike.
public struct CleanRestrictions: Sendable, Equatable {
    /// Every clean is a dry run (managed `dryRun: true`).
    public let forceDryRun: Bool
    /// The most an automatic clean may take (managed `autoCleanCapBytes`); nil = not managed.
    public let autoCleanCap: Int64?

    public static let none = CleanRestrictions(forceDryRun: false, autoCleanCap: nil)

    public init(forceDryRun: Bool, autoCleanCap: Int64?) {
        self.forceDryRun = forceDryRun
        self.autoCleanCap = autoCleanCap
    }

    public init(managed: ManagedConfig?) {
        self.init(forceDryRun: managed?.dryRun == true, autoCleanCap: managed?.autoCleanCapBytes)
    }

    /// `base` lowered to the managed cap; a managed cap of 0 or less takes nothing.
    public func cap(_ base: Int64) -> Int64 {
        guard let autoCleanCap else { return base }
        return min(base, max(autoCleanCap, 0))
    }
}
