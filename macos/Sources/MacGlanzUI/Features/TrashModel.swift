// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MacGlanzCore
import Observation

/// How much is in the Trash, and the way to it. MacGlanz never empties it (REQ-JNK-05).
@MainActor
@Observable
public final class TrashModel {
    struct Dependencies {
        let inspector: any TrashInspecting
        let opener: any TrashOpening
    }

    /// Bytes in the Trash; nil until measured or when it cannot be read.
    public internal(set) var trashSize: Int64?
    /// Bumped on every Trash re-check, so views re-evaluate `canUndo` even when the Trash
    /// was emptied outside the app (e.g. in Finder while MacGlanz stayed open).
    public internal(set) var trashRevision = 0
    var activationObserver: NSObjectProtocol?
    /// Runs when the app comes to the front again: the disk may have changed meanwhile.
    @ObservationIgnored var didReturn: @MainActor () async -> Void = {}
    private let dependencies: Dependencies?

    /// Previews have no Trash to open.
    public var isUnavailable: Bool { dependencies == nil }

    init(_ dependencies: Dependencies?) {
        self.dependencies = dependencies
    }

    /// Whether this moved item can still be put back; unknown (previews) counts as yes.
    func contains(_ url: URL) -> Bool {
        dependencies?.inspector.contains(url) ?? true
    }

    /// The same question for work off the main thread; nil in previews.
    var inspector: (any TrashInspecting)? { dependencies?.inspector }

    /// Measures the Trash again, after a scan and after a clean (undo ends with a scan).
    /// Off the main thread: a Trash with many files takes a while, and the menu bar asks every few seconds.
    public func refreshTrashSize() async {
        guard let inspector = dependencies?.inspector else { return }
        trashSize = await Task.detached { inspector.trashSize() }.value
    }

    /// Re-checks the Trash and bumps `trashRevision`, so Undo buttons re-evaluate after the
    /// Trash was emptied in Finder while MacGlanz was running.
    public func recheckTrash() {
        trashRevision += 1
        Task { await refreshTrashSize() }
    }

    /// The window's periodic check. Measuring walks the whole Trash, so it waits while another app
    /// is in front; coming back re-checks at once (`startActivationWatcher`).
    public func recheckWhileInUse(appIsActive: Bool) {
        if appIsActive { recheckTrash() }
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
                await self?.didReturn()
            }
        }
    }

    public func openTrash() {
        dependencies?.opener.openTrash()
    }
}
