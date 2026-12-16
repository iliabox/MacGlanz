// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// A test clock: fresh instance per test, time only moves when the test says so.
public final class MockClock: Clock {
    private let state: Mutex<Date>

    public init(_ now: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
        state = Mutex(now)
    }

    public func now() -> Date {
        state.withLock { $0 }
    }

    public func set(_ date: Date) {
        state.withLock { $0 = date }
    }

    public func advance(by interval: TimeInterval) {
        state.withLock { $0 = $0.addingTimeInterval(interval) }
    }
}
