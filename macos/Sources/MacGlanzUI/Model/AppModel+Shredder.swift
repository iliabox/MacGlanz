// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// The Shredder (SPEC-001 REQ-SAF-06, SPEC-009 REQ-PRV-05, owner decision 4A): off until turned
/// on in Settings; then one selected large file can be removed permanently after two
/// confirmations that say the overwrite cannot be guaranteed on SSDs and APFS. Never a protected
/// path, never in dry-run mode, never undoable.
extension AppModel {
    public func setAllowsShredding(_ allows: Bool) {
        services?.preferences.setAllowsShredding(allows)
        allowsShredding = allows
        logEvent(.settingsChanged, ["setting": "shredder", "value": "\(allows)"])
    }

    /// Whether the Shredder may be offered for a file in the list.
    public func canShred(fileID: String) -> Bool {
        guard let services, allowsShredding, !isDryRun, !isCleaning, let item = largeFileItem(fileID: fileID) else { return false }
        return !ProtectedPaths.isProtected(item.path, homeDirectory: services.homeDirectory)
    }

    public func requestShred(fileID: String) {
        guard canShred(fileID: fileID), let item = largeFileItem(fileID: fileID) else { return }
        shredError = nil
        pendingConfirmation = PendingConfirmation(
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
            pendingConfirmation = PendingConfirmation(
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
        guard let services, let item = largeFileItems.first(where: { PathMath.path(of: $0.path) == path }),
              canShred(fileID: LargeFile.id(for: item))
        else { return }
        let shredder = services.shredder
        let url = item.path
        do {
            try await Task.detached { try shredder.shred(url) }.value
            logEvent(.itemShredded, ["path": PathMath.path(of: url), "size": "\(item.size)"])
            largeFileItems.removeAll { $0.id == item.id }
            fileSelection.remove(LargeFile.id(for: item))
            refreshFiles()
            removeFromSpaceMap([url])
            removeFromDuplicates([url])
        } catch {
            shredError = loc("“\(url.lastPathComponent)” could not be shredded: \(Self.shredFailureReason(error))")
        }
    }

    private func largeFileItem(fileID: String) -> ScanItem? {
        largeFileItems.first { LargeFile.id(for: $0) == fileID }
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
