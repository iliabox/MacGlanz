// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// A fake in-use checker for tests: programmed paths, records the calls, can be told to fail.
/// Every test creates its own instance.
public final class StubOpenFileChecker: OpenFileChecking, @unchecked Sendable {
    private struct State {
        var paths: Set<String>
        var calls = 0
        var error: (any Error)?
    }

    private let state: Mutex<State>

    public init(paths: Set<String> = []) {
        state = Mutex(State(paths: paths))
    }

    public var calls: Int { state.withLock { $0.calls } }

    public func failWith(_ error: any Error) {
        state.withLock { $0.error = error }
    }

    public func inUsePaths() async throws -> Set<String> {
        try state.withLock { state in
            state.calls += 1
            if let error = state.error { throw error }
            return state.paths
        }
    }
}
