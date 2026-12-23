// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import Observation

/// Large & old files (SPEC-005): the list, what is selected in it and what can be done with it.
@MainActor
@Observable
public final class LargeFilesModel: ItemListingFeature {
    struct Dependencies {
        let clock: any Clock
        let homeDirectory: URL
        let filePresenter: any FilePresenting
        let ignoreStore: any IgnoreListStore
        let shredder: any FileShredding
        /// The Shredder's switch in Settings.
        let allowsShredding: @MainActor () -> Bool
    }

    /// SPEC-005 default: a file not changed for a year counts as old.
    static let oldFileAge: TimeInterval = 365 * 86_400

    /// Found by the last scan; `files` shows them.
    public internal(set) var largeFileItems: [ScanItem] = []
    public internal(set) var files: [LargeFile]
    public var fileSelection: Set<LargeFile.ID> = []
    public var fileFilter: FileFilter = .all
    /// Why the last shred failed.
    public internal(set) var shredError: String?
    /// Runs after files were added to the ignore list: every list hides them.
    @ObservationIgnored var didIgnore: @MainActor () -> Void = {}
    /// Runs after a file was shredded: it leaves every list.
    @ObservationIgnored var didShred: @MainActor ([URL]) -> Void = { _ in }
    let session: CleanSession
    let events: EventLog
    let dependencies: Dependencies?

    /// The real app shows only what the scan finds; previews, without dependencies, show `samples`.
    init(session: CleanSession, events: EventLog, samples: [LargeFile], _ dependencies: Dependencies?) {
        self.session = session
        self.events = events
        self.dependencies = dependencies
        files = dependencies == nil ? samples : []
    }

    public var visibleFiles: [LargeFile] { files.filter(fileFilter.includes) }

    public var selectedFiles: [LargeFile] { files.filter { fileSelection.contains($0.id) } }

    public var selectedFilesSize: Int64 { selectedFiles.reduce(0) { $0 + $1.size } }

    public var totalFilesSize: Int64 { files.reduce(0) { $0 + $1.size } }

    public func requestMoveFilesToTrash() {
        guard !fileSelection.isEmpty else { return }
        session.ask({
            PendingConfirmation(
                kind: .moveFilesToTrash,
                title: loc("Move \(fileSelection.count) items to the Trash?"),
                message: loc("They will free \(selectedFilesSize.byteString). You can put them back from the Trash."),
                confirmTitle: loc("Move to Trash"),
                isDestructive: false
            )
        }, unlessDryRun: startMovingSelectedFilesToTrash)
    }

    public func startMovingSelectedFilesToTrash() {
        guard session.canStart else { return }
        Task { await moveSelectedFilesToTrash() }
    }

    /// The user has confirmed; the Cleaner still checks every path.
    public func moveSelectedFilesToTrash() async {
        guard session.canStart else { return }
        let items = largeFileItems.filter { fileSelection.contains(LargeFile.id(for: $0)) }
        await session.move(items)
        fileSelection = fileSelection.intersection(files.map(\.id))
    }

    public func revealFiles(_ ids: Set<LargeFile.ID>) {
        dependencies?.filePresenter.reveal(urls(of: ids))
    }

    public func quickLookFiles(_ ids: Set<LargeFile.ID>) {
        dependencies?.filePresenter.preview(urls(of: ids))
    }

    /// Adds the files to the ignore list and hides them. Nothing happens to the files.
    public func ignoreFiles(_ ids: Set<LargeFile.ID>) {
        guard let dependencies, !session.isCleaning else { return }
        do {
            for url in urls(of: ids) {
                try dependencies.ignoreStore.add(path: url)
            }
        } catch {
            session.warnings.append(loc("The ignore list could not be saved."))
            return
        }
        fileSelection.subtract(ids)
        didIgnore()
    }

    /// Takes over a finished scan.
    func load(_ report: ScanReport) {
        largeFileItems = report.items.filter { $0.category == .largeOldFiles }
        fileSelection = []
        refreshFiles()
    }

    /// Drops everything, e.g. when a chosen folder was removed.
    func clear() {
        largeFileItems = []
        files = []
        fileSelection = []
    }

    func hide(_ ignored: IgnoreList) {
        largeFileItems.removeAll(where: ignored.isIgnored)
        refreshFiles()
    }

    func itemsRemoved(_ paths: [URL]) {
        let gone = Set(paths.map { PathMath.path(of: $0) })
        largeFileItems.removeAll { gone.contains(PathMath.path(of: $0.path)) }
        refreshFiles()
    }

    /// The scan after an undo lists what came back.
    func itemsRestored() async {}

    private func refreshFiles() {
        guard let dependencies else { return }
        let oldBefore = dependencies.clock.now().addingTimeInterval(-Self.oldFileAge)
        files = largeFileItems.map { LargeFile(item: $0, homeDirectory: dependencies.homeDirectory, oldBefore: oldBefore) }
    }

    private func urls(of ids: Set<LargeFile.ID>) -> [URL] {
        largeFileItems.filter { ids.contains(LargeFile.id(for: $0)) }.map(\.path)
    }
}
