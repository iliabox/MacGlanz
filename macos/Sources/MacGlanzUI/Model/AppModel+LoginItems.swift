// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Login items (SPEC-007 REQ-APP-05), read only: MacGlanz lists them and shows them in Finder;
/// the person changes them in System Settings.
extension AppModel {
    /// Reads the LaunchAgents folders off the main thread.
    public func loadLoginItems() async {
        guard let services else { return }
        let listing = services.loginItems
        loginItems = await Task.detached { listing.loginItems() }.value
    }

    public var loginItemsStartingCount: Int { loginItems.filter(\.startsAtLogin).count }

    public func revealLoginItem(_ item: LoginItem) {
        services?.filePresenter.reveal([item.plist])
    }

    public func openLoginItemSettings() {
        services?.loginItemSettings.openLoginItemSettings()
    }
}
