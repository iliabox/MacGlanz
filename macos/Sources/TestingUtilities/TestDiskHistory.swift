// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// A capturer that returns a fixed snapshot; records the root and time it was asked with.
public final class StubSnapshotCapturer: SnapshotCapturing, @unchecked Sendable {
    private let state: Mutex<(snapshot: DiskSnapshot, calls: [(root: URL, takenAt: Date)])>

    public init(_ snapshot: DiskSnapshot) {
        state = Mutex((snapshot, []))
    }

    public var calls: [(root: URL, takenAt: Date)] {
        state.withLock { $0.calls }
    }

    public func capture(root: URL, takenAt: Date) async -> DiskSnapshot {
        state.withLock { state in
            state.calls.append((root, takenAt))
            return state.snapshot
        }
    }
}

/// An in-memory `SnapshotStore` for tests; every test creates its own instance.
public final class InMemorySnapshotStore: SnapshotStore, @unchecked Sendable {
    private struct State {
        var stored: [DiskSnapshot] = []
        var failRead = false
        var failSave = false
    }

    private let state = Mutex(State())

    public init(_ snapshots: [DiskSnapshot] = []) {
        state.withLock { $0.stored = snapshots }
    }

    public var failRead: Bool {
        get { state.withLock { $0.failRead } }
        set { state.withLock { $0.failRead = newValue } }
    }

    public var failSave: Bool {
        get { state.withLock { $0.failSave } }
        set { state.withLock { $0.failSave = newValue } }
    }

    public var saved: [DiskSnapshot] {
        state.withLock { $0.stored }
    }

    public func save(_ snapshot: DiskSnapshot) throws {
        try state.withLock { state in
            if state.failSave { throw CocoaError(.fileWriteUnknown) }
            state.stored.append(snapshot)
        }
    }

    public func snapshots() throws -> [DiskSnapshot] {
        try state.withLock { state in
            if state.failRead { throw CocoaError(.fileReadCorruptFile) }
            return state.stored.sorted { $0.takenAt > $1.takenAt }
        }
    }

    public func prune(keeping policy: RetentionPolicy) throws {
        state.withLock { state in
            state.stored = policy.select(state.stored)
        }
    }
}
