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

/// A folder as the Similar Photos card lists it.
public struct PhotoFolderRow: Identifiable, Sendable, Equatable {
    public let folder: URL
    public let status: PhotoFolderStatus
    /// ~/Pictures while nothing else is chosen; there is nothing to remove then.
    public let isDefault: Bool
    public var id: String { PathMath.path(of: folder) }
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
        /// The regular edition's own choice; nil in the App Store edition, where Settings has the folders.
        let preferences: (any PhotoFolderPreference)?
        let homeDirectory: URL
    }

    var state = SimilarPhotosState()
    /// Empty in the App Store edition.
    public private(set) var folderRows: [PhotoFolderRow] = []
    private(set) var searchTask: Task<Void, Never>?
    private let session: CleanSession
    private let dependencies: Dependencies?

    init(session: CleanSession, _ dependencies: Dependencies?) {
        self.session = session
        self.dependencies = dependencies
        refreshFolders()
    }

    /// True where the card lets the person choose the folders.
    public var choosesFolders: Bool { dependencies?.preferences != nil }

    /// False when none of the chosen folders can be searched, so a search would look like it found nothing.
    public var hasFolderToSearch: Bool {
        !choosesFolders || folderRows.contains { $0.status == .searched }
    }

    /// Looks at the folders again, e.g. after a drive was connected.
    public func refreshFolders() {
        guard let dependencies, let preferences = dependencies.preferences, let finder = dependencies.finder else { return }
        let chosen = preferences.photoFolders.map { URL(filePath: $0, directoryHint: .isDirectory) }
        let folders = chosen.isEmpty ? [Self.pictures(dependencies)] : chosen
        folderRows = folders.map {
            PhotoFolderRow(folder: $0, status: finder.status(ofRoot: $0), isDefault: chosen.isEmpty)
        }
    }

    /// The first folder added joins ~/Pictures, which the card showed until then.
    public func addFolder(_ folder: URL) {
        let path = PathMath.path(of: folder.resolvingSymlinksInPath())
        var paths = folderRows.map(\.id)
        guard !paths.contains(path) else { return }
        paths.append(path)
        choose(paths)
    }

    /// Removing the last folder brings ~/Pictures back.
    public func removeFolder(_ row: PhotoFolderRow) {
        choose(folderRows.map(\.id).filter { $0 != row.id })
    }

    /// Saves the choice and drops the results, which may come from a folder no longer chosen.
    private func choose(_ paths: [String]) {
        guard let dependencies, let preferences = dependencies.preferences, !isFindingSimilarPhotos, !session.isCleaning
        else { return }
        preferences.setPhotoFolders(paths == [PathMath.path(of: Self.pictures(dependencies))] ? [] : paths)
        state = SimilarPhotosState()
        refreshFolders()
    }

    private static func pictures(_ dependencies: Dependencies) -> URL {
        dependencies.homeDirectory.appending(path: "Pictures", directoryHint: .isDirectory)
    }

    /// Where to look now; nil when the chosen folders are all out of reach.
    private func searchRoots() -> [URL]? {
        guard choosesFolders else { return dependencies?.chosenFolders() ?? [] }
        refreshFolders()
        // An empty list would mean ~/Pictures to the finder, which the person did not choose.
        let roots = folderRows.filter { $0.status == .searched }.map(\.folder)
        return roots.isEmpty ? nil : roots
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
        guard let finder = dependencies?.finder, !isFindingSimilarPhotos, !Task.isCancelled,
              let roots = searchRoots()
        else { return }
        let before = state.phase
        state.phase = .searching(progress: 0)
        let result = await finder.find(roots: roots, minSize: Self.minSimilarPhotoSize)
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
