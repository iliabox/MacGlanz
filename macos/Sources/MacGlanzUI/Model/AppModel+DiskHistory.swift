// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Disk history (SPEC-015): a snapshot of the disk index is stored after every completed scan,
/// manual or scheduled (REQ-HST-01); the Changes view diffs two stored snapshots (REQ-HST-02).
extension AppModel {
    /// REQ-HST-01: after a completed scan, build a snapshot from the disk index (top 100k
    /// entries) and store it. A store that cannot be written is logged (SPEC-014) and rebuilt
    /// by the next scan's fresh snapshot (§6).
    func captureSnapshot(actor: AuditActor) async {
        guard let services, let capturer = services.snapshotCapturer, let store = services.snapshotStore else { return }
        let snapshot = await capturer.capture(root: services.homeDirectory, takenAt: services.clock.now())
        do {
            try store.save(snapshot)
            try? store.prune(keeping: .default)
            logEvent(.snapshotSaved, actor: actor, ["entries": "\(snapshot.entries.count)"])
        } catch {
            logEvent(.snapshotStoreCorrupt, actor: actor, ["error": String(describing: error)])
        }
        loadDiskHistory()
    }

    /// Reads the stored snapshots, newest first. An unreadable store shows as empty and is
    /// logged (SPEC-014 §6); the next completed scan stores a fresh snapshot, rebuilding it.
    public func loadDiskHistory() {
        guard let store = services?.snapshotStore else {
            diskSnapshots = []
            return
        }
        do {
            diskSnapshots = try store.snapshots()
        } catch {
            diskSnapshots = []
            logEvent(.snapshotStoreCorrupt, ["error": String(describing: error)])
        }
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

    /// The diff grouped by top-level folder (REQ-HST-02/03), nil when there is nothing to diff.
    public var changesSummary: ChangesSummary? {
        guard let diff = changesDiff, let services else { return nil }
        return ChangesSummary.summarize(diff, home: services.homeDirectory)
    }
}
