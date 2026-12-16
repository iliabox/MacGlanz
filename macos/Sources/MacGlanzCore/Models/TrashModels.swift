// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Reads how much the user's Trash holds (SPEC-004 REQ-JNK-05). Read only: MacGlanz never
/// empties the Trash, macOS does.
public protocol TrashInspecting: Sendable {
    /// Bytes in the Trash; nil when the Trash cannot be read (no Full Disk Access).
    func trashSize() -> Int64?
    /// True while the item is still in the Trash and can be put back; false once macOS emptied it.
    func contains(_ trashURL: URL) -> Bool
}

/// Shows the Trash to the user, in Finder, where they empty it (SPEC-004 REQ-JNK-05).
public protocol TrashOpening: Sendable {
    @MainActor func openTrash()
}

/// Shows files to the user without changing them: Reveal in Finder and Quick Look (SPEC-005).
public protocol FilePresenting: Sendable {
    @MainActor func reveal(_ urls: [URL])
    @MainActor func preview(_ urls: [URL])
}
