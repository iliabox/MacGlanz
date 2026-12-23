// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// A screen that lists files (SPEC-024 REQ-SOL-07): cleaning, shredding and undo tell every such
/// screen the same way, so a new one is only added to the list.
@MainActor
protocol ItemListingFeature: AnyObject {
    /// Files that are no longer where they were, however they went.
    func itemsRemoved(_ urls: [URL])
    /// Files came back from the Trash.
    func itemsRestored() async
}
