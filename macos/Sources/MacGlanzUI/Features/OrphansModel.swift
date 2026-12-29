// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Observation

public enum OrphanPhase: Equatable, Sendable {
    case idle
    case searching
    case ready
}

/// Leftovers of removed apps (SPEC-007 REQ-APP-04): found on request, nothing checked at first
@MainActor
@Observable
public final class OrphansModel: ItemListingFeature {
    struct Dependencies {
        let orphanFinder: any OrphanFinding
    }

    public internal(set) var orphanPhase: OrphanPhase = .idle
    public internal(set) var orphans: [Orphan] = []
    var checkedOrphanPaths: Set<String> = []
    private let session: CleanSession
    private let dependencies: Dependencies?

    init(session: CleanSession, _ dependencies: Dependencies?) {
        self.session = session
        self.dependencies = dependencies
    }

    public func startFindingOrphans() {
        guard orphanPhase != .searching else { return }
        Task { await findOrphans() }
    }

    /// Reads ~/Library off the main thread.
    public func findOrphans() async {
        guard let dependencies, orphanPhase != .searching else { return }
        orphanPhase = .searching
        let finder = dependencies.orphanFinder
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
            .map { ScanItem(path: $0.path, size: $0.freeableSize, category: .appLeftovers, diskSize: $0.size) }
    }

    public var orphansToMoveCount: Int { orphansToMove.count }
    public var orphansToMoveSize: Int64 { orphansToMove.reduce(0) { $0 + $1.size } }

    public func requestMoveOrphansToTrash() {
        guard session.canStart, !orphansToMove.isEmpty else { return }
        let size = orphansToMoveSize.byteString
        session.ask({
            PendingConfirmation(
                kind: .moveOrphansToTrash,
                title: loc("Move \(orphansToMoveCount) leftovers to the Trash?"),
                message: loc("They will free \(size). You can put them back with Undo or from History."),
                confirmTitle: loc("Move to Trash"),
                isDestructive: false
            )
        }, unlessDryRun: startMovingOrphansToTrash)
    }

    public func startMovingOrphansToTrash() {
        guard session.canStart else { return }
        Task { await moveOrphansToTrash() }
    }

    /// The person has confirmed; the Cleaner still checks every path (SPEC-001).
    public func moveOrphansToTrash() async {
        guard session.canStart else { return }
        await session.move(orphansToMove)
    }

    func itemsRemoved(_ paths: [URL]) {
        let moved = Set(paths.map { PathMath.path(of: $0) })
        guard !moved.isEmpty, orphanPhase == .ready else { return }
        orphans = orphans.compactMap { orphan in
            let left = orphan.leftovers.filter { !moved.contains($0.id) }
            return left.isEmpty ? nil : Orphan(bundleID: orphan.bundleID, leftovers: left)
        }
        checkedOrphanPaths.subtract(moved)
    }

    /// Leftovers that came back show again.
    func itemsRestored() async {
        if orphanPhase == .ready { await findOrphans() }
    }
}
