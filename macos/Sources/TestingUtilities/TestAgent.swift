// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// A fake network reading for tests: returns programmed totals in order. Every test creates
/// its own instance.
public final class StubNetworkActivity: NetworkActivityReading, @unchecked Sendable {
    private let state = Mutex<[Int64]>([])

    public init(totals: [Int64] = []) {
        state.withLock { $0 = totals }
    }

    public func totalBytes() -> (received: Int64, sent: Int64)? {
        state.withLock { totals in
            guard let total = totals.first else { return nil }
            if totals.count > 1 { totals.removeFirst() }
            return (received: total / 2, sent: total - total / 2)
        }
    }
}

/// A fake network sampler for UI tests: returns amed rates in order.
public final class StubNetworkSampler: NetworkActivitySampling, @unchecked Sendable {
    private let state = Mutex<[Int64?]>([])

    public init(rates: [Int64?] = []) {
        state.withLock { $0 = rates }
    }

    public func bytesPerSecond() -> Int64? {
        state.withLock { rates in
            guard let rate = rates.first else { return nil }
            if rates.count > 1 { rates.removeFirst() }
            return rate
        }
    }
}

/// A fake login-item registrar for tests: records the requested state and can be told to fail.
public final class StubAgentLoginItem: AgentLoginItemControlling, @unchecked Sendable {
    private struct State {
        var registered: Bool
        var error: (any Error)?
    }

    private let state: Mutex<State>

    public init(registered: Bool = false, error: (any Error)? = nil) {
        state = Mutex(State(registered: registered, error: error))
    }

    public var isRegistered: Bool { state.withLock { $0.registered } }

    public func setRegistered(_ registered: Bool) throws {
        try state.withLock { state in
            if let error = state.error { throw error }
            state.registered = registered
        }
    }
}
