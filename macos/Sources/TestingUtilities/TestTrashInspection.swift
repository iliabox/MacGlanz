// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// A Trash of a given size; nil means it cannot be read. The size can change during a test.
/// Every Trash URL is contained until `empty()` simulates macOS emptying the Trash in Finder.
public final class StubTrashInspector: TrashInspecting {
    private let state: Mutex<Int64?>
    private let remaining: Mutex<Set<URL>?> = Mutex(nil)
    private let asked = Mutex(0)

    /// How often `contains` was asked: each one is a look at the disk in the app.
    public var lookups: Int { asked.withLock { $0 } }

    public init(size: Int64?) {
        state = Mutex(size)
    }

    public var size: Int64? {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }

    public func trashSize() -> Int64? {
        size
    }

    public func contains(_ trashURL: URL) -> Bool {
        asked.withLock { $0 += 1 }
        return remaining.withLock { $0?.contains(trashURL) ?? true }
    }

    /// Empties the Trash: no recorded item can be put back anymore.
    public func empty() {
        remaining.withLock { $0 = [] }
    }
}

/// Counts how often the Trash was shown instead of opening Finder.
public final class SpyTrashOpener: TrashOpening {
    private let state = Mutex(0)

    public init() {}

    public var openCount: Int { state.withLock { $0 } }

    @MainActor
    public func openTrash() {
        state.withLock { $0 += 1 }
    }
}
