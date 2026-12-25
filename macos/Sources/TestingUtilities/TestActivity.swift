// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import Synchronization

/// What the test says is running; nothing until told.
public final class StubActivity: ActivityChecking {
    private struct State {
        var running: Set<String> = []
        var isUnknown = false
        var questions = 0
        var later: (after: Int, change: @Sendable (StubActivity) -> Void)?
    }

    private let state = Mutex(State())

    public init() {}

    /// Bundle ids and process names that run from now on.
    public func run(_ names: String...) {
        state.withLock { $0.running.formUnion(names) }
    }

    /// From now on nothing can be told.
    public func becomeUnknown() {
        state.withLock { $0.isUnknown = true }
    }

    /// Applies `change` once `questions` have been answered: the Mac does not stand still between two checks.
    public func change(after questions: Int, _ change: @escaping @Sendable (StubActivity) -> Void) {
        state.withLock { $0.later = (questions, change) }
    }

    public func isAppRunning(bundleID: String) -> Bool? { answer(bundleID) }

    public func isProcessRunning(name: String) -> Bool? { answer(name) }

    private func answer(_ name: String) -> Bool? {
        let due = state.withLock { state -> (@Sendable (StubActivity) -> Void)? in
            state.questions += 1
            guard let later = state.later, state.questions > later.after else { return nil }
            state.later = nil
            return later.change
        }
        due?(self)
        return state.withLock { $0.isUnknown ? nil : $0.running.contains(name) }
    }
}
