// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import Observation

/// The opt-in Shredder (SPEC-001 REQ-SAF-06), offered for files of the large-files list only.
@MainActor
@Observable
public final class ShredderModel {
    struct Dependencies {
        let shredder: any FileShredding
        let homeDirectory: URL
        /// The Shredder's switch in Settings.
        let allowsShredding: @MainActor () -> Bool
    }

    /// Why the last shred failed.
    public internal(set) var shredError: String?
    /// Runs after a file was shredded: it leaves every list.
    @ObservationIgnored var didShred: @MainActor ([URL]) -> Void = { _ in }
    private let session: CleanSession
    private let events: EventLog
    private let files: LargeFilesModel
    private let dependencies: Dependencies?

    init(session: CleanSession, events: EventLog, files: LargeFilesModel, _ dependencies: Dependencies?) {
        self.session = session
        self.events = events
        self.files = files
        self.dependencies = dependencies
    }

    /// Whether the Shredder may be offered for a file in the list.
    public func canShred(fileID: String) -> Bool {
        guard let dependencies, dependencies.allowsShredding(), !session.isDryRun, !session.isCleaning,
              let item = files.item(fileID: fileID)
        else { return false }
        return !ProtectedPaths.isProtected(item.path, homeDirectory: dependencies.homeDirectory)
    }

    public func requestShred(fileID: String) {
        guard canShred(fileID: fileID), let item = files.item(fileID: fileID) else { return }
        shredError = nil
        session.pendingConfirmation = PendingConfirmation(
            kind: .shredFile(path: PathMath.path(of: item.path), confirmedOnce: false),
            title: loc("Shred “\(item.path.lastPathComponent)”?"),
            message: loc("Shredding overwrites the file and deletes it without the Trash.") + " "
                + loc("On SSDs and APFS old copies can survive the overwrite; FileVault is the reliable protection."),
            confirmTitle: loc("Continue"),
            isDestructive: false
        )
    }

    /// The first yes asks again; the second shreds.
    func confirmShred(path: String, confirmedOnce: Bool) {
        guard confirmedOnce else {
            session.pendingConfirmation = PendingConfirmation(
                kind: .shredFile(path: path, confirmedOnce: true),
                title: loc("Delete “\(URL(filePath: path).lastPathComponent)” permanently?"),
                message: loc("This cannot be undone. The file will not be in the Trash or in History."),
                confirmTitle: loc("Shred"),
                isDestructive: true
            )
            return
        }
        Task { await shredFile(path: path) }
    }

    /// Shreds one file from the large-files list off the main thread.
    public func shredFile(path: String) async {
        guard let dependencies, let item = files.largeFileItems.first(where: { PathMath.path(of: $0.path) == path }),
              canShred(fileID: LargeFile.id(for: item))
        else { return }
        let shredder = dependencies.shredder
        let url = item.path
        do {
            try await Task.detached { try shredder.shred(url) }.value
            events.record(.itemShredded, ["path": PathMath.path(of: url), "size": "\(item.size)"])
            files.fileSelection.remove(LargeFile.id(for: item))
            didShred([url])
        } catch {
            shredError = loc("“\(url.lastPathComponent)” could not be shredded: \(Self.shredFailureReason(error))")
        }
    }

    /// A plain sentence for the refusals of SPEC-022 REQ-SEC-05; anything else keeps the system's words.
    static func shredFailureReason(_ error: any Error) -> String {
        switch error as? MacGlanzError {
        case .hardLinked?: loc("the file has another name too, and overwriting it would damage that one")
        case .sparseFile?: loc("the file is much larger than the space it uses, so it cannot be overwritten safely")
        case .changedSinceCheck?: loc("the file changed while it was being shredded")
        default: error.localizedDescription
        }
    }
}
