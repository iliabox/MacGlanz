// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Observation

/// Login items, read only, and the way to System Settings (SPEC-007 REQ-APP-05).
@MainActor
@Observable
public final class LoginItemsModel {
    struct Dependencies {
        let loginItems: any LoginItemListing
        let loginItemSettings: any LoginItemSettingsOpening
        let filePresenter: any FilePresenting
    }

    /// Read when the tab opens.
    public internal(set) var loginItems: [LoginItem] = []
    private let dependencies: Dependencies?

    init(_ dependencies: Dependencies?) {
        self.dependencies = dependencies
    }

    /// Reads the LaunchAgents folders off the main thread.
    public func loadLoginItems() async {
        guard let listing = dependencies?.loginItems else { return }
        loginItems = await Task.detached { listing.loginItems() }.value
    }

    public var loginItemsStartingCount: Int { loginItems.filter(\.startsAtLogin).count }

    public func revealLoginItem(_ item: LoginItem) {
        dependencies?.filePresenter.reveal([item.plist])
    }

    public func openLoginItemSettings() {
        dependencies?.loginItemSettings.openLoginItemSettings()
    }
}
