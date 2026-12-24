// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Observation

/// Which section of the window shows.
@MainActor
@Observable
public final class Navigation {
    public var selection: AppSection? = .smartScan

    /// The one way the sidebar and the ⌘1–⌘9 shortcuts switch sections (REQ-UI-10).
    public func select(_ section: AppSection) {
        selection = section
    }
}
