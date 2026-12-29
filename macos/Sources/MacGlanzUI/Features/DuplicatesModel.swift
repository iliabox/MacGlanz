// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Observation

public enum DuplicatePhase: Equatable, Sendable {
    case idle
    case searching(progress: Double)
    case ready
}

/// Duplicates (SPEC-006): the groups found, the copy kept in each and the copies marked for the
/// Trash. Nothing is marked until the person marks it.
@MainActor
@Observable
public final class DuplicatesModel: ItemListingFeature {
    struct Dependencies {
        let finder: any DuplicateFinding
        /// The App Store edition looks only at the chosen folders; empty means everywhere usual.
        let chosenFolders: @MainActor () -> [URL]
        let filePresenter: any FilePresenting
    }

    public internal(set) var duplicatePhase: DuplicatePhase = .idle
    public internal(set) var duplicateGroups: [DuplicateGroup] = [] {
        didSet { knownToMove = nil }
    }
    public internal(set) var duplicateWarnings: [String] = []
    /// Group id → path of the copy kept, when it is not the group's first.
    var duplicateKeepers: [String: String] = [:] {
        didSet { knownToMove = nil }
    }
    /// Copies the person marked, by path. Empty right after a search.
    var markedDuplicates: Set<String> = [] {
        didSet { knownToMove = nil }
    }
    /// `duplicatesToMove` as last worked out; nil after a change of what it comes from.
    @ObservationIgnored private var knownToMove: [ScanItem]?
    private let session: CleanSession
    private let dependencies: Dependencies?

    init(session: CleanSession, _ dependencies: Dependencies?) {
        self.session = session
        self.dependencies = dependencies
    }

    public var isFindingDuplicates: Bool {
        if case .searching = duplicatePhase { return true }
        return false
    }

    public func startFindingDuplicates() {
        guard !isFindingDuplicates else { return }
        Task { await findDuplicates() }
    }

    public func findDuplicates() async {
        guard let dependencies, !isFindingDuplicates else { return }
        duplicatePhase = .searching(progress: 0)
        let context = ScanContext(roots: dependencies.chosenFolders())
        let result = await dependencies.finder.findDuplicates(context) { [weak self] fraction in
            Task { @MainActor in self?.updateDuplicateProgress(fraction) }
        }
        duplicateGroups = result.groups
        duplicateWarnings = result.warnings
        duplicateKeepers = [:]
        markedDuplicates = []
        duplicatePhase = .ready
    }

    /// The copy that stays: never moved, never marked.
    public func duplicateKeeper(of group: DuplicateGroup) -> URL {
        let files = Self.files(of: group)
        return duplicateKeepers[group.id].flatMap { kept in files.first { PathMath.path(of: $0) == kept } } ?? group.original
    }

    public func keepDuplicate(_ path: URL, in group: DuplicateGroup) {
        guard Self.files(of: group).contains(where: { PathMath.path(of: $0) == PathMath.path(of: path) }) else { return }
        duplicateKeepers[group.id] = PathMath.path(of: path)
        markedDuplicates.remove(PathMath.path(of: path))
    }

    public func isDuplicateMarked(_ path: URL, in group: DuplicateGroup) -> Bool {
        PathMath.path(of: path) != PathMath.path(of: duplicateKeeper(of: group))
            && markedDuplicates.contains(PathMath.path(of: path))
    }

    public func toggleDuplicate(_ path: URL, in group: DuplicateGroup) {
        let key = PathMath.path(of: path)
        guard key != PathMath.path(of: duplicateKeeper(of: group)) else { return }
        if markedDuplicates.contains(key) {
            markedDuplicates.remove(key)
        } else {
            markedDuplicates.insert(key)
        }
    }

    /// Marks every copy except each group's kept copy.
    public func selectAllDuplicatesExceptKeepers() {
        for group in duplicateGroups {
            let kept = PathMath.path(of: duplicateKeeper(of: group))
            for file in Self.files(of: group) where PathMath.path(of: file) != kept {
                markedDuplicates.insert(PathMath.path(of: file))
            }
        }
    }

    public func deselectAllDuplicates() {
        markedDuplicates.removeAll()
    }

    /// Every copy that can be marked: all files of all groups minus one kept copy each.
    public var markableDuplicatesCount: Int {
        duplicateGroups.reduce(0) { $0 + $1.copies.count }
    }

    /// Every marked copy; a group's kept copy is never in it. Worked out once until something
    /// changes: the screen reads it several times on every redraw.
    var duplicatesToMove: [ScanItem] {
        // Read even when the answer is known, so the screen is drawn again when one of them changes.
        _ = (duplicateGroups, duplicateKeepers, markedDuplicates)
        if let knownToMove { return knownToMove }
        let items = duplicateGroups.flatMap { group in
            Self.files(of: group)
                .filter { isDuplicateMarked($0, in: group) }
                .map { ScanItem(path: $0, size: group.freeableBytes(of: $0), category: .duplicates) }
        }
        knownToMove = items
        return items
    }

    public var duplicatesToMoveCount: Int { duplicatesToMove.count }
    public var duplicatesToMoveSize: Int64 { duplicatesToMove.reduce(0) { $0 + $1.size } }

    public func requestMoveDuplicatesToTrash() {
        guard session.canStart, !duplicatesToMove.isEmpty else { return }
        let size = duplicatesToMoveSize.byteString
        session.ask({
            PendingConfirmation(
                kind: .moveDuplicatesToTrash,
                title: loc("Move \(duplicatesToMoveCount) duplicates to the Trash?"),
                message: loc("They will free \(size). One copy of each file stays. You can put them back with Undo or from History."),
                confirmTitle: loc("Move to Trash"),
                isDestructive: false
            )
        }, unlessDryRun: startMovingDuplicatesToTrash)
    }

    public func startMovingDuplicatesToTrash() {
        guard session.canStart else { return }
        Task { await moveDuplicatesToTrash() }
    }

    /// The person has confirmed; the Cleaner still checks every path (SPEC-001).
    public func moveDuplicatesToTrash() async {
        guard session.canStart else { return }
        await session.move(duplicatesToMove)
    }

    public func revealDuplicate(_ path: URL) {
        dependencies?.filePresenter.reveal([path])
    }

    public func quickLookDuplicate(_ path: URL) {
        dependencies?.filePresenter.preview([path])
    }

    func itemsRestored() async {
        if duplicatePhase == .ready { await findDuplicates() }
    }

    /// Called when a clean finishes: moved files leave their group, and a group with one file
    /// left is no longer a group.
    func itemsRemoved(_ paths: [URL]) {
        let moved = Set(paths.map { PathMath.path(of: $0) })
        guard !moved.isEmpty, duplicatePhase == .ready else { return }
        duplicateGroups = duplicateGroups.compactMap { group in
            let left = Self.files(of: group).filter { !moved.contains(PathMath.path(of: $0)) }
            guard let first = left.first, left.count > 1 else {
                duplicateKeepers[group.id] = nil
                return nil
            }
            if let kept = duplicateKeepers[group.id], moved.contains(kept) { duplicateKeepers[group.id] = nil }
            return DuplicateGroup(
                hash: group.hash, size: group.size, original: first, copies: Array(left.dropFirst()),
                sharing: group.sharing
            )
        }
        markedDuplicates.subtract(moved)
    }

    private func updateDuplicateProgress(_ fraction: Double) {
        guard isFindingDuplicates else { return }
        duplicatePhase = .searching(progress: fraction)
    }

    private static func files(of group: DuplicateGroup) -> [URL] {
        [group.original] + group.copies
    }
}
