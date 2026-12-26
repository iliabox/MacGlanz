// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore

/// What the screens of one edition offer (SPEC-023 §4). The sandboxed App Store edition hides
/// what it cannot do; whole modules are hidden by `AppSection.visible`.
public struct EditionFeatures: Sendable {
    private let isMAS: Bool

    public init(isMAS: Bool = BuildFlavor.isMAS) {
        self.isMAS = isMAS
    }

    /// The tiles under the storage bar of Smart Scan.
    public var summarySections: [AppSection] {
        [AppSection.cleanup, .storage, .applications].filter { !isMAS || $0.existsInAppStoreEdition }
    }

    /// System junk, with browser caches and auto-clean.
    public var cleansJunk: Bool { !isMAS }

    public var hasMenuBarItem: Bool { !isMAS }

    /// Full Disk Access does not apply to a sandboxed app: it asks for folders instead.
    public var asksForFullDiskAccess: Bool { !isMAS }
}
