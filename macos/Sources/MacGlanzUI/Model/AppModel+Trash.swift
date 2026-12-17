// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation
import MacGlanzCore

/// The Trash on System Junk (SPEC-004 REQ-JNK-05, owner decision): MacGlanz shows how much the
/// Trash holds and opens it in Finder. It never empties the Trash; macOS does.
extension AppModel {
    /// Measures the Trash again, after a scan and after a clean (undo ends with a scan).
    /// Off the main thread: a Trash with many files takes a while, and the menu bar asks every few seconds.
    public func refreshTrashSize() async {
        guard let inspector = services?.trashInspector else { return }
        trashSize = await Task.detached { inspector.trashSize() }.value
    }

    /// Re-checks the Trash and bumps `trashRevision`, so Undo buttons re-evaluate after the
    /// Trash was emptied in Finder while MacGlanz was running.
    public func recheckTrash() {
        trashRevision += 1
        Task { await refreshTrashSize() }
    }

    /// Watches app activation: coming back from Finder (where the Trash is emptied and files on
    /// disk change) re-checks the Trash and re-reads disk usage, so neither goes stale.
    public func startActivationWatcher() {
        guard activationObserver == nil else { return }
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.recheckTrash()
                await self?.refreshDiskUsage()
            }
        }
    }

    public func openTrash() {
        services?.trashOpener.openTrash()
    }
}
