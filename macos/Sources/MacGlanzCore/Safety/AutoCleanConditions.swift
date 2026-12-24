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

    public init(activity: (any ActivityChecking)? = nil) {
        self.activity = activity
    }

    /// True unless every program the rule names is known to be closed.
    func isInUse(_ rule: PathRule) -> Bool {
        let apps = rule.skipWhileRunning ?? []
        let processes = rule.skipWhileProcess ?? []
        return !apps.allSatisfy { activity?.isAppRunning(bundleID: $0) == false }
            || !processes.allSatisfy { activity?.isProcessRunning(name: $0) == false }
    }
}
