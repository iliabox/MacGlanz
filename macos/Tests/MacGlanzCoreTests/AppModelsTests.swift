// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// The app models' computed properties (SPEC-007).
final class AppModelsTests: XCTestCase {
    func testALoginItemIsIdentifiedByItsPlistPath() {
        let item = LoginItem(
            label: "com.example.agent", program: "/usr/local/bin/agent", startsAtLogin: true,
            scope: .currentUser, plist: URL(filePath: "/Users/test/Library/LaunchAgents/com.example.agent.plist")
        )
        XCTAssertEqual(item.id, "/Users/test/Library/LaunchAgents/com.example.agent.plist")
        XCTAssertEqual(item.scope, .currentUser)
    }

    func testAnAppUpdateIsIdentifiedByItsAppPath() {
        let update = AppUpdate(
            appPath: URL(filePath: "/Applications/Zed.app"), name: "Zed",
            installedVersion: "1.0", newVersion: "2.0"
        )
        XCTAssertEqual(update.id, "/Applications/Zed.app")
    }

    func testAnOrphanIsIdentifiedByItsBundleIDAndSizedByItsLeftovers() {
        let orphan = Orphan(bundleID: "com.gone.App", leftovers: [
            Leftover(path: URL(filePath: "/Users/test/Library/Caches/com.gone.App"), size: 100),
            Leftover(path: URL(filePath: "/Users/test/Library/Preferences/com.gone.App.plist"), size: 5)
        ])
        XCTAssertEqual(orphan.id, "com.gone.App")
        XCTAssertEqual(orphan.size, 105)
        XCTAssertEqual(orphan.leftovers.first?.id, "/Users/test/Library/Caches/com.gone.App")
    }
}
