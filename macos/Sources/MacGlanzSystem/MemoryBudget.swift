// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Lets threads work at once only while what they need together stays within `limit` bytes. One
/// that needs more than all of it waits to be alone, so nothing is too large to be done at all.
final class MemoryBudget: @unchecked Sendable {
    private let limit: Int64
    /// Guards `spent`.
    private let condition = NSCondition()
    private var spent: Int64 = 0

    init(limit: Int64) {
        self.limit = max(0, limit)
    }

    /// Runs `body` as soon as `cost` bytes are free, on the calling thread.
    func spend<Output>(_ cost: Int64, _ body: () -> Output) -> Output {
        let share = min(max(0, cost), limit)
        condition.withLock {
            while spent + share > limit { condition.wait() }
            spent += share
        }
        defer {
            condition.withLock {
                spent -= share
                condition.broadcast()
            }
        }
        return body()
    }
}
