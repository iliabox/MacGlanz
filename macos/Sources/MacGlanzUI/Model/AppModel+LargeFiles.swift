// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Large & old files (SPEC-005 REQ-STO-02): Smart Scan fills the list; selected files go to
/// the Trash through the Cleaner after confirmation, with Undo and a History entry.
extension AppModel {
    /// SPEC-005 default: a file not changed for a year counts as old.
    static let oldFileAge: TimeInterval = 365 * 86_400

    public func startMovingSelectedFilesToTrash() {
        guard services != nil, !isScanning, !isCleaning else { return }
        Task { await moveSelectedFilesToTrash() }
    }

    /// The user has confirmed (`confirm(_:)`); the Cleaner still checks every path.
    public func moveSelectedFilesToTrash() async {
        guard let services, !isScanning, !isCleaning else { return }
        let items = largeFileItems.filter { fileSelection.contains(LargeFile.id(for: $0)) }
        await moveToTrash(items, using: services)
        fileSelection = fileSelection.intersection(files.map(\.id))
    }

    func refreshFiles() {
        guard let services else { return }
        let oldBefore = services.clock.now().addingTimeInterval(-Self.oldFileAge)
        files = largeFileItems.map { LargeFile(item: $0, homeDirectory: services.homeDirectory, oldBefore: oldBefore) }
    }
}
