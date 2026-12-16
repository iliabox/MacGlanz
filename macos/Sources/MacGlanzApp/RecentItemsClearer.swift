// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Clears the recent-items lists by resetting their defaults domain (SPEC-009 REQ-PRV-03).
/// A fixed, closed list — never an interpolated domain. Not undoable, so the UI warns first.
public struct RecentItemsClearer: RecentItemsClearing {
    public init() {}

    public func clearRecentItems() throws -> [String] {
        let defaults = UserDefaults.standard
        for domain in RecentItemsDomain.list {
            defaults.removePersistentDomain(forName: domain)
        }
        defaults.synchronize()
        return RecentItemsDomain.list
    }
}
