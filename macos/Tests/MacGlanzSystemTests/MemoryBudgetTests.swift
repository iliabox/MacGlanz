// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
@testable import MacGlanzSystem
import Synchronization
import XCTest

/// SPEC-017: photos decoded at once stay within a memory limit.
final class MemoryBudgetTests: XCTestCase {
    private struct Use {
        var now: Int64 = 0
        var most: Int64 = 0
        var done = 0
    }

    func testThoseAtWorkTogetherStayWithinTheLimit() {
        let budget = MemoryBudget(limit: 100)
        let spent = Mutex(Use())

        DispatchQueue.concurrentPerform(iterations: 64) { index in
            let cost = Int64(10 + index % 5 * 10)
            budget.spend(cost) {
                spent.withLock {
                    $0.now += cost
                    $0.most = max($0.most, $0.now)
                }
                Thread.sleep(forTimeInterval: 0.001)
                spent.withLock {
                    $0.now -= cost
                    $0.done += 1
                }
            }
        }

        XCTAssertLessThanOrEqual(spent.withLock { $0.most }, 100)
        XCTAssertEqual(spent.withLock { $0.done }, 64)
    }

    func testWhatNeedsMoreThanTheLimitStillRuns() {
        let budget = MemoryBudget(limit: 100)

        XCTAssertEqual(budget.spend(1000) { "done" }, "done")
        XCTAssertEqual(budget.spend(-1) { "done" }, "done")
    }
}
