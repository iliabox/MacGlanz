// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import Synchronization

/// What the test says is running; nothing until told.
public final class StubActivity: ActivityChecking {
    private let running = Mutex<Set<String>>([])

    public init() {}

    /// Bundle ids and process names that run from now on.
    public func run(_ names: String...) {
        running.withLock { $0.formUnion(names) }
    }

    public func isAppRunning(bundleID: String) -> Bool? { running.withLock { $0.contains(bundleID) } }

    public func isProcessRunning(name: String) -> Bool? { running.withLock { $0.contains(name) } }
}
