// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// What runs on the Mac right now.
public protocol ActivityChecking: Sendable {
    /// Whether an app with this bundle id runs; nil when that cannot be told.
    func isAppRunning(bundleID: String) -> Bool?
    /// Whether a process of this name runs; nil when that cannot be told.
    func isProcessRunning(name: String) -> Bool?
}

/// What an automatic clean knows about the Mac, to judge what a rule requires (SPEC-013 §7). A rule
/// that asks for something which cannot be told here is not cleaned.
public struct AutoCleanConditions: Sendable {
    let activity: (any ActivityChecking)?

    let index: (any DiskIndexing)?
    let now: Date

    public init(activity: (any ActivityChecking)? = nil, index: (any DiskIndexing)? = nil, now: Date = Date()) {
        self.activity = activity
        self.index = index
        self.now = now
    }

    /// True unless the rule asks for no age, or everything in the item is known to be that old.
    func isTooNew(_ path: URL, for rule: PathRule) -> Bool {
        guard let days = rule.minAgeDays else { return false }
        guard let changed = index?.newestChange(of: path) else { return true }
        return now.timeIntervalSince(changed) < TimeInterval(days) * 86_400
    }

    /// True unless every program the rule names is known to be closed.
    func isInUse(_ rule: PathRule) -> Bool {
        let apps = rule.skipWhileRunning ?? []
        let processes = rule.skipWhileProcess ?? []
        return !apps.allSatisfy { activity?.isAppRunning(bundleID: $0) == false }
            || !processes.allSatisfy { activity?.isProcessRunning(name: $0) == false }
    }
}
