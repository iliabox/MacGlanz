// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// A fake recent-items clearer for tests: records the calls and can be told to fail.
/// Every test creates its own instance.
public final class StubRecentItemsClearer: RecentItemsClearing, @unchecked Sendable {
    private let state: Mutex<(calls: Int, fail: Bool)>

    public init(fail: Bool = false) {
        state = Mutex((calls: 0, fail: fail))
    }

    public var calls: Int { state.withLock { $0.calls } }

    public func clearRecentItems() throws -> [String] {
        try state.withLock { state in
            state.calls += 1
            if state.fail { throw CocoaError(.fileWriteUnknown) }
            return RecentItemsDomain.list
        }
    }
}
