// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Observation

/// The similar-photos state, kept out of the main model file (file-length limit).
struct SimilarPhotosState {
    var phase: DuplicatePhase = .idle
    var result: SimilarPhotoResult?
    /// Marked copies by path; empty after every find — the person marks by hand (REQ-PHO-03).
    var marked: Set<String> = []
}

/// Similar photos (SPEC-017): the groups found and the copies the person marked.
@MainActor
@Observable
public final class SimilarPhotosModel: ItemListingFeature {
    struct Dependencies {
        /// Nil in previews.
        let finder: (any SimilarPhotoFinding)?
        /// The App Store edition looks only at the chosen folders; empty means everywhere usual.
        let chosenFolders: @MainActor () -> [URL]
    }

    var state = SimilarPhotosState()
    private(set) var searchTask: Task<Void, Never>?
    private let session: CleanSession
    private let dependencies: Dependencies?

    init(session: CleanSession, _ dependencies: Dependencies?) {
        self.session = session
        self.dependencies = dependencies
    }

    public var isFindingSimilarPhotos: Bool {
        if case .searching = state.phase { return true }
        return false
    }

    public var similarPhotoGroups: [SimilarPhotoGroup] { state.result?.groups ?? [] }
    public var similarPhotoPlaceholders: [SimilarPhoto] { state.result?.placeholders ?? [] }
    public var similarPhotoWarnings: [String] { state.result?.warnings ?? [] }

    /// The smallest photo checked, so thumbnails and icons do not flood the list.
    public static let minSimilarPhotoSize: Int64 = 512 * 1024

    public func findSimilarPhotos() async {
        guard let finder = dependencies?.finder, !isFindingSimilarPhotos, !Task.isCancelled else { return }
        let before = state.phase
        state.phase = .searching(progress: 0)
        let result = await finder.find(roots: dependencies?.chosenFolders() ?? [], minSize: Self.minSimilarPhotoSize)
        // A stopped search leaves what was there before it.
        guard !Task.isCancelled else {
            state.phase = before
            return
        }
        state = SimilarPhotosState(phase: .ready, result: result, marked: [])
    }

    public func startFindingSimilarPhotos() {
        guard searchTask == nil else { return }
        searchTask = Task {
            await findSimilarPhotos()
            searchTask = nil
        }
    }

    public func stopFindingSimilarPhotos() {
        searchTask?.cancel()
    }

    /// Marks/unmarks a copy. Placeholders are never markable: they are not downloaded (REQ-PHO-07).
    /// The last unmarked photo of a group is not markable either: one photo always stays.
    public func toggleSimilarPhotoMark(_ photo: SimilarPhoto) {
        if state.marked.contains(photo.path) {
            state.marked.remove(photo.path)
        } else if !photo.iCloudPlaceholder, let group = similarPhotoGroup(of: photo), !isKept(photo, in: group) {
            state.marked.insert(photo.path)
        }
    }

    public func isSimilarPhotoMarked(_ photo: SimilarPhoto) -> Bool {
        state.marked.contains(photo.path)
    }

    /// True for the one photo left unmarked in its group; unmark another photo to free it.
    public func isSimilarPhotoKept(_ photo: SimilarPhoto) -> Bool {
        similarPhotoGroup(of: photo).map { isKept(photo, in: $0) } ?? false
    }

    private func similarPhotoGroup(of photo: SimilarPhoto) -> SimilarPhotoGroup? {
        similarPhotoGroups.first { $0.photos.contains { $0.path == photo.path } }
    }

    private func isKept(_ photo: SimilarPhoto, in group: SimilarPhotoGroup) -> Bool {
        group.photos.allSatisfy { ($0.path == photo.path) != isSimilarPhotoMarked($0) }
    }

    /// The marked copies plus their Live Photo `.mov` companions — the pair is kept together.
    /// A companion that a staying photo shares (IMG_1.heic and IMG_1.jpg) stays with that photo.
    public var similarPhotosToMove: [ScanItem] {
        let photos = similarPhotoGroups.flatMap(\.photos)
        var skipped = Set(photos.filter { !isSimilarPhotoMarked($0) }.compactMap(\.livePhotoCompanion))
        var items: [ScanItem] = []
        for photo in photos where isSimilarPhotoMarked(photo) {
            items.append(ScanItem(
                path: URL(filePath: photo.path), size: photo.freeableSize, category: .duplicates, diskSize: photo.size
            ))
            if let companion = photo.livePhotoCompanion, skipped.insert(companion).inserted {
                items.append(ScanItem(path: URL(filePath: companion), size: 0, category: .duplicates))
            }
        }
        return items
    }

    /// The photos are not looked for again after an undo.
    func itemsRestored() async {}

    /// Called when a clean finishes: moved photos leave their group, and one photo is not a group.
    func itemsRemoved(_ paths: [URL]) {
        let moved = Set(paths.map { PathMath.path(of: $0) })
        guard !moved.isEmpty, let result = state.result else { return }
        let groups = result.groups.compactMap { group in
            let left = group.photos.filter { !moved.contains($0.path) }
            return left.count > 1 ? SimilarPhotoGroup(hash: group.hash, photos: left) : nil
        }
        state.result = SimilarPhotoResult(
            groups: groups, placeholders: result.placeholders.filter { !moved.contains($0.path) }, warnings: result.warnings
        )
        state.marked.formIntersection(groups.flatMap(\.photos).map(\.path))
    }

    public var similarPhotosToMoveCount: Int { similarPhotosToMove.count }

    public func requestMoveSimilarPhotosToTrash() {
        guard session.canStart, !similarPhotosToMove.isEmpty else { return }
        session.ask({
            PendingConfirmation(
                kind: .moveSimilarPhotosToTrash,
                title: loc("Move \(similarPhotosToMoveCount) photos to the Trash?"),
                message: loc("The kept copy of each group stays. You can put the moved photos back with Undo or from History."),
                confirmTitle: loc("Move to Trash"),
                isDestructive: false
            )
        }, unlessDryRun: startMovingSimilarPhotosToTrash)
    }

    public func startMovingSimilarPhotosToTrash() {
        guard session.canStart else { return }
        Task { await moveSimilarPhotosToTrash() }
    }

    /// The person has confirmed; the Cleaner still checks every path (SPEC-001).
    public func moveSimilarPhotosToTrash() async {
        guard session.canStart else { return }
        await session.move(similarPhotosToMove)
    }
}
