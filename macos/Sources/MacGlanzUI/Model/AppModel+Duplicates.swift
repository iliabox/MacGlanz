// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

public enum DuplicatePhase: Equatable, Sendable {
    case idle
    case searching(progress: Double)
    case ready
}

/// Duplicates (SPEC-006). Owner decisions: a separate Find Duplicates button; in every group
/// exactly one copy is kept (the first by path unless another is chosen) and can never be
/// marked; nothing is marked after a search — the person marks copies by hand, or with
/// Select All (except the kept copy) / Deselect All; marked copies go to the Trash through the
/// Cleaner, confirmed, with History and Undo.
extension AppModel {
    public var isFindingDuplicates: Bool {
        if case .searching = duplicatePhase { return true }
        return false
    }

    public func startFindingDuplicates() {
        guard !isFindingDuplicates else { return }
        Task { await findDuplicates() }
    }

    public func findDuplicates() async {
        guard let services, !isFindingDuplicates else { return }
        duplicatePhase = .searching(progress: 0)
        let result = await services.duplicateFinder.findDuplicates(ScanContext(roots: chosenFolders)) { [weak self] fraction in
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

    /// Every marked copy; a group's kept copy is never in it.
    var duplicatesToMove: [ScanItem] {
        duplicateGroups.flatMap { group in
            Self.files(of: group)
                .filter { isDuplicateMarked($0, in: group) }
                .map { ScanItem(path: $0, size: group.size, category: .duplicates) }
        }
    }

    public var duplicatesToMoveCount: Int { duplicatesToMove.count }
    public var duplicatesToMoveSize: Int64 { duplicatesToMove.reduce(0) { $0 + $1.size } }

    public func requestMoveDuplicatesToTrash() {
        guard services != nil, !duplicatesToMove.isEmpty, !isCleaning, !isScanning else { return }
        // A check moves nothing, so it needs no question.
        if isDryRun { return startMovingDuplicatesToTrash() }
        let size = duplicatesToMoveSize.byteString
        pendingConfirmation = PendingConfirmation(
            kind: .moveDuplicatesToTrash,
            title: loc("Move \(duplicatesToMoveCount) duplicates to the Trash?"),
            message: loc("They will free \(size). One copy of each file stays. You can put them back with Undo or from History."),
            confirmTitle: loc("Move to Trash"),
            isDestructive: false
        )
    }

    public func startMovingDuplicatesToTrash() {
        guard services != nil, !isScanning, !isCleaning else { return }
        Task { await moveDuplicatesToTrash() }
    }

    /// The person has confirmed; the Cleaner still checks every path (SPEC-001).
    public func moveDuplicatesToTrash() async {
        guard let services, !isScanning, !isCleaning else { return }
        await moveToTrash(duplicatesToMove, using: services)
    }

    /// A path with the home folder written as `~`.
    public func displayPath(_ path: URL) -> String {
        guard let services else { return PathMath.path(of: path) }
        return PathMath.abbreviatingHome(path, homeDirectory: services.homeDirectory)
    }

    public func revealDuplicate(_ path: URL) {
        revealPath(path)
    }

    /// Shows any file of a list in Finder.
    public func revealPath(_ path: URL) {
        services?.filePresenter.reveal([path])
    }

    public func quickLookDuplicate(_ path: URL) {
        services?.filePresenter.preview([path])
    }

    /// Called when a clean finishes: moved files leave their group, and a group with one file
    /// left is no longer a group.
    func removeFromDuplicates(_ paths: [URL]) {
        let moved = Set(paths.map { PathMath.path(of: $0) })
        guard !moved.isEmpty, duplicatePhase == .ready else { return }
        duplicateGroups = duplicateGroups.compactMap { group in
            let left = Self.files(of: group).filter { !moved.contains(PathMath.path(of: $0)) }
            guard let first = left.first, left.count > 1 else {
                duplicateKeepers[group.id] = nil
                return nil
            }
            if let kept = duplicateKeepers[group.id], moved.contains(kept) { duplicateKeepers[group.id] = nil }
            return DuplicateGroup(hash: group.hash, size: group.size, original: first, copies: Array(left.dropFirst()))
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
