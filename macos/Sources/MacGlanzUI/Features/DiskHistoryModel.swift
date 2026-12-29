// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Observation

/// Disk snapshots and what changed between two of them (SPEC-015).
@MainActor
@Observable
public final class DiskHistoryModel {
    struct Dependencies {
        /// Both nil in previews.
        let store: (any SnapshotStore)?
        let capturer: (any SnapshotCapturing)?
        let homeDirectory: URL
        let clock: any Clock
    }

    /// Newest first; empty until the first snapshot is stored.
    public internal(set) var diskSnapshots: [DiskSnapshot] = []
    /// Which two snapshots the Changes view diffs, as indices into `diskSnapshots`.
    public var changesOlderIndex = 1 {
        didSet { Task { await compare() } }
    }
    public var changesNewerIndex = 0 {
        didSet { Task { await compare() } }
    }
    /// Snapshots are being read or compared: each holds up to a hundred thousand files.
    public private(set) var isLoading = false
    /// The diff of the two chosen snapshots grouped by top-level folder (REQ-HST-02/03), nil when
    /// there is nothing to diff. Kept, because a screen reads it each time it draws.
    public private(set) var changesSummary: ChangesSummary?
    private let events: EventLog
    private let dependencies: Dependencies?

    init(events: EventLog, _ dependencies: Dependencies?) {
        self.events = events
        self.dependencies = dependencies
    }

    /// REQ-HST-01: after a completed scan, build a snapshot from the disk index (top 100k
    /// entries) and store it. A store that cannot be written is logged (SPEC-014) and rebuilt
    /// by the next scan's fresh snapshot (§6).
    func captureSnapshot(actor: AuditActor) async {
        guard let dependencies, let capturer = dependencies.capturer, let store = dependencies.store else { return }
        let snapshot = await capturer.capture(root: dependencies.homeDirectory, takenAt: dependencies.clock.now())
        do {
            try await Task.detached {
                try store.save(snapshot)
                try? store.prune(keeping: .default)
            }.value
            events.record(.snapshotSaved, actor: actor, ["entries": "\(snapshot.entries.count)"])
        } catch {
            events.record(.snapshotStoreCorrupt, actor: actor, ["error": String(describing: error)])
        }
        await loadDiskHistory()
    }

    /// Reads the stored snapshots, newest first. An unreadable store shows as empty and is
    /// logged (SPEC-014 §6); the next completed scan stores a fresh snapshot, rebuilding it.
    public func loadDiskHistory() async {
        guard let store = dependencies?.store else {
            diskSnapshots = []
            return
        }
        isLoading = true
        do {
            diskSnapshots = try await Task.detached { try store.snapshots() }.value
        } catch {
            diskSnapshots = []
            events.record(.snapshotStoreCorrupt, ["error": String(describing: error)])
        }
        await compare()
    }

    /// Works out `changesSummary` off the main thread. A choice made meanwhile wins.
    private func compare() async {
        guard let pair = changesSnapshots, let home = dependencies?.homeDirectory else {
            changesSummary = nil
            isLoading = false
            return
        }
        isLoading = true
        let chosen = (changesOlderIndex, changesNewerIndex)
        let summary = await Task.detached {
            ChangesSummary.summarize(DiskDiffer().diff(pair.older, pair.newer), home: home)
        }.value
        guard chosen == (changesOlderIndex, changesNewerIndex) else { return }
        changesSummary = summary
        isLoading = false
    }

    /// The two snapshots the Changes view diffs, older first; nil with fewer than two stored
    /// or when both pickers point at the same one.
    public var changesSnapshots: (older: DiskSnapshot, newer: DiskSnapshot)? {
        guard diskSnapshots.count >= 2 else { return nil }
        let older = min(max(changesOlderIndex, 0), diskSnapshots.count - 1)
        let newer = min(max(changesNewerIndex, 0), diskSnapshots.count - 1)
        guard older != newer else { return nil }
        return (diskSnapshots[older], diskSnapshots[newer])
    }

    /// The diff of the two chosen snapshots (REQ-HST-02), nil when there is nothing to diff.
    public var changesDiff: DiskDiff? {
        guard let pair = changesSnapshots else { return nil }
        return DiskDiffer().diff(pair.older, pair.newer)
    }
}
