// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Recent items (SPEC-009 REQ-PRV-03): clearing resets a defaults domain, which cannot go through
/// the Trash and cannot be undone — so it always asks first, with a warning, and is logged.
extension AppModel {
    public var canClearRecentItems: Bool { services?.recentItems != nil }

    public func requestClearRecentItems() {
        guard services?.recentItems != nil else { return }
        pendingConfirmation = PendingConfirmation(
            kind: .clearRecentItems,
            title: loc("Clear recent items?"),
            message: loc("Clears the recent apps and documents in the Apple menu. This cannot be undone."),
            confirmTitle: loc("Clear Recent Items"),
            isDestructive: true
        )
    }

    /// The person confirmed (the warning is in the dialog); runs the port and logs the result.
    public func clearRecentItems() {
        guard let clearer = services?.recentItems else { return }
        do {
            let domains = try clearer.clearRecentItems()
            recentItemsError = nil
            logEvent(.recentItemsCleared, ["result": "done", "domains": domains.joined(separator: ",")])
        } catch {
            recentItemsError = String(describing: error)
            logEvent(.recentItemsCleared, ["result": "failed", "error": String(describing: error)])
        }
    }
}
