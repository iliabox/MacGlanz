// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

public enum OrphanPhase: Equatable, Sendable {
    case idle
    case searching
    case ready
}

/// Leftovers of removed apps (SPEC-007 REQ-APP-04, owner decision 8A): a separate list, found
/// by exact bundle id on request, with nothing checked; checked items go to the Trash through the
/// Cleaner, confirmed, with History and Undo.
extension AppModel {
    public func startFindingOrphans() {
        guard orphanPhase != .searching else { return }
        Task { await findOrphans() }
    }

    /// Reads ~/Library off the main thread.
    public func findOrphans() async {
        guard let services, orphanPhase != .searching else { return }
        orphanPhase = .searching
        let finder = services.orphanFinder
        orphans = await Task.detached { finder.orphans() }.value
        checkedOrphanPaths = []
        orphanPhase = .ready
    }

    public func isOrphanLeftoverChecked(_ leftover: Leftover) -> Bool {
        checkedOrphanPaths.contains(leftover.id)
    }

    /// Every file of the app is checked.
    public func isOrphanChecked(_ orphan: Orphan) -> Bool {
        orphan.leftovers.allSatisfy(isOrphanLeftoverChecked)
    }

    public func toggleOrphanLeftover(_ leftover: Leftover) {
        if checkedOrphanPaths.contains(leftover.id) {
            checkedOrphanPaths.remove(leftover.id)
        } else {
            checkedOrphanPaths.insert(leftover.id)
        }
    }

    /// Checks every file of the app, or unchecks them all when all are checked.
    public func toggleOrphan(_ orphan: Orphan) {
        let ids = Set(orphan.leftovers.map(\.id))
        if isOrphanChecked(orphan) {
            checkedOrphanPaths.subtract(ids)
        } else {
            checkedOrphanPaths.formUnion(ids)
        }
    }

    var orphansToMove: [ScanItem] {
        orphans.flatMap(\.leftovers)
            .filter(isOrphanLeftoverChecked)
            .map { ScanItem(path: $0.path, size: $0.size, category: .appLeftovers) }
    }

    public var orphansToMoveCount: Int { orphansToMove.count }
    public var orphansToMoveSize: Int64 { orphansToMove.reduce(0) { $0 + $1.size } }

    public func requestMoveOrphansToTrash() {
        guard services != nil, !orphansToMove.isEmpty, !isCleaning, !isScanning else { return }
        // A check moves nothing, so it needs no question.
        if isDryRun { return startMovingOrphansToTrash() }
        let size = orphansToMoveSize.byteString
        pendingConfirmation = PendingConfirmation(
            kind: .moveOrphansToTrash,
            title: loc("Move \(orphansToMoveCount) leftovers to the Trash?"),
            message: loc("They will free \(size). You can put them back with Undo or from History."),
            confirmTitle: loc("Move to Trash"),
            isDestructive: false
        )
    }

    public func startMovingOrphansToTrash() {
        guard services != nil, !isScanning, !isCleaning else { return }
        Task { await moveOrphansToTrash() }
    }

    /// The person has confirmed; the Cleaner still checks every path (SPEC-001).
    public func moveOrphansToTrash() async {
        guard let services, !isScanning, !isCleaning else { return }
        await moveToTrash(orphansToMove, using: services)
    }

    /// Called when a clean finishes: moved files leave the list, and so does an app with none left.
    func removeMovedOrphans(_ paths: [URL]) {
        let moved = Set(paths.map { PathMath.path(of: $0) })
        guard !moved.isEmpty, orphanPhase == .ready else { return }
        orphans = orphans.compactMap { orphan in
            let left = orphan.leftovers.filter { !moved.contains($0.id) }
            return left.isEmpty ? nil : Orphan(bundleID: orphan.bundleID, leftovers: left)
        }
        checkedOrphanPaths.subtract(moved)
    }
}
