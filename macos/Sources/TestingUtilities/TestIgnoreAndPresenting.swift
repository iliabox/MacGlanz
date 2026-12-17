// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// An ignore list kept in memory. `failsToSave` simulates an unwritable file,
/// `isUnreadable` a damaged one.
public final class InMemoryIgnoreListStore: IgnoreListStore {
    private let state: Mutex<IgnoreList>
    private let failsToSave: Bool
    public let isUnreadable: Bool

    public init(_ list: IgnoreList = IgnoreList(), failsToSave: Bool = false, isUnreadable: Bool = false) {
        state = Mutex(list)
        self.failsToSave = failsToSave
        self.isUnreadable = isUnreadable
    }

    public var current: IgnoreList { state.withLock { $0 } }

    public func add(path: URL) throws {
        if failsToSave { throw CocoaError(.fileWriteNoPermission) }
        state.withLock { $0 = $0.adding(path: path) }
    }

    public func remove(path: String) throws {
        if failsToSave { throw CocoaError(.fileWriteNoPermission) }
        state.withLock { $0 = $0.removing(path: path) }
    }
}

/// Records which files were revealed or previewed instead of opening Finder.
public final class SpyFilePresenter: FilePresenting {
    private struct Calls {
        var revealed: [[URL]] = []
        var previewed: [[URL]] = []
    }

    private let state = Mutex(Calls())

    public init() {}

    public var revealed: [[URL]] { state.withLock { $0.revealed } }
    public var previewed: [[URL]] { state.withLock { $0.previewed } }

    @MainActor
    public func reveal(_ urls: [URL]) {
        state.withLock { $0.revealed.append(urls) }
    }

    @MainActor
    public func preview(_ urls: [URL]) {
        state.withLock { $0.previewed.append(urls) }
    }
}
