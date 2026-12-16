// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// The similar-photos state, kept out of the main model file (file-length limit).
struct SimilarPhotosState {
    var phase: DuplicatePhase = .idle
    var result: SimilarPhotoResult?
    /// Marked copies by path; empty after every find — the person marks by hand (REQ-PHO-03).
    var marked: Set<String> = []
}

/// Similar photos (SPEC-017): near-identical groups found read-only; the person marks the
/// copies to remove, and only marked copies — with their Live Photo `.mov` companions — go to
/// the Trash through the Cleaner, confirmed, with History, Undo and audit (REQ-PHO-03/04/06).
extension AppModel {
    public var isFindingSimilarPhotos: Bool {
        if case .searching = similarPhotosState.phase { return true }
        return false
    }

    public var similarPhotoGroups: [SimilarPhotoGroup] { similarPhotosState.result?.groups ?? [] }
    public var similarPhotoPlaceholders: [SimilarPhoto] { similarPhotosState.result?.placeholders ?? [] }
    public var similarPhotoWarnings: [String] { similarPhotosState.result?.warnings ?? [] }

    /// The smallest photo checked, so thumbnails and icons do not flood the list.
    public static let minSimilarPhotoSize: Int64 = 512 * 1024

    public func findSimilarPhotos() async {
        guard let finder = services?.similarPhotoFinder, !isFindingSimilarPhotos else { return }
        similarPhotosState.phase = .searching(progress: 0)
        let result = await finder.find(roots: [], minSize: Self.minSimilarPhotoSize)
        similarPhotosState = SimilarPhotosState(phase: .ready, result: result, marked: [])
    }

    /// Marks/unmarks a copy. Placeholders are never markable: they are not downloaded (REQ-PHO-07).
    public func toggleSimilarPhotoMark(_ photo: SimilarPhoto) {
        guard !photo.iCloudPlaceholder else { return }
        if similarPhotosState.marked.contains(photo.path) {
            similarPhotosState.marked.remove(photo.path)
        } else {
            similarPhotosState.marked.insert(photo.path)
        }
    }

    public func isSimilarPhotoMarked(_ photo: SimilarPhoto) -> Bool {
        similarPhotosState.marked.contains(photo.path)
    }

    /// The marked copies plus their Live Photo `.mov` companions — the pair is kept together.
    public var similarPhotosToMove: [ScanItem] {
        var items: [ScanItem] = []
        for group in similarPhotoGroups {
            for photo in group.photos where similarPhotosState.marked.contains(photo.path) {
                items.append(ScanItem(path: URL(filePath: photo.path), size: photo.size, category: .duplicates))
                if let companion = photo.livePhotoCompanion {
                    items.append(ScanItem(path: URL(filePath: companion), size: 0, category: .duplicates))
                }
            }
        }
        return items
    }

    public var similarPhotosToMoveCount: Int { similarPhotosToMove.count }

    public func requestMoveSimilarPhotosToTrash() {
        guard services != nil, !similarPhotosToMove.isEmpty, !isCleaning, !isScanning else { return }
        // A check moves nothing, so it needs no question.
        if isDryRun { return startMovingSimilarPhotosToTrash() }
        pendingConfirmation = PendingConfirmation(
            kind: .moveSimilarPhotosToTrash,
            title: loc("Move \(similarPhotosToMoveCount) photos to the Trash?"),
            message: loc("The kept copy of each group stays. You can put the moved photos back with Undo or from History."),
            confirmTitle: loc("Move to Trash"),
            isDestructive: false
        )
    }

    public func startMovingSimilarPhotosToTrash() {
        guard services != nil, !isScanning, !isCleaning else { return }
        Task { await moveSimilarPhotosToTrash() }
    }

    /// The person has confirmed; the Cleaner still checks every path (SPEC-001).
    public func moveSimilarPhotosToTrash() async {
        guard let services, !isScanning, !isCleaning else { return }
        await moveToTrash(similarPhotosToMove, using: services)
    }
}
