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

    func testAnOrphanIsIdentifiedByItsBundleIDAndSizedByItsLeftovers() {
        let orphan = Orphan(bundleID: "com.gone.App", leftovers: [
            Leftover(path: URL(filePath: "/Users/test/Library/Caches/com.gone.App"), size: 100),
            Leftover(path: URL(filePath: "/Users/test/Library/Preferences/com.gone.App.plist"), size: 5)
        ])
        XCTAssertEqual(orphan.id, "com.gone.App")
        XCTAssertEqual(orphan.size, 105)
        XCTAssertEqual(orphan.leftovers.first?.id, "/Users/test/Library/Caches/com.gone.App")
    }

    func testALeftoverIsChosenByDefaultOnlyWhenItSurelyBelongsToTheAppAlone() {
        func app(_ bundleID: String, _ name: String, _ path: String) -> AppInfo {
            AppInfo(bundleID: bundleID, name: name, path: URL(filePath: path))
        }
        let atlas = app("com.example.Atlas", "Atlas", "/Applications/Atlas.app")
        let copy = app("COM.EXAMPLE.ATLAS", "Atlas Old", "/Applications/Atlas Old.app")
        let namesake = app("org.other.Atlas", "atlas", "/Users/test/Applications/Atlas.app")
        let cache = Leftover(path: URL(filePath: "/Users/test/Library/Caches/com.example.Atlas"), size: 1)
        let logs = Leftover(path: URL(filePath: "/Users/test/Library/Logs/Atlas"), size: 1, match: .name)

        XCTAssertTrue(cache.compared(for: atlas, with: [atlas]).isSelectedByDefault)
        XCTAssertTrue(cache.compared(for: atlas, with: [atlas, namesake]).isSelectedByDefault)
        XCTAssertEqual(cache.compared(for: atlas, with: [atlas, copy]).sharedWith, copy.path)
        XCTAssertFalse(cache.compared(for: atlas, with: [atlas, copy]).isSelectedByDefault)
        XCTAssertFalse(logs.compared(for: atlas, with: [atlas]).isSelectedByDefault, "a name alone is a guess")
        XCTAssertNil(logs.compared(for: atlas, with: [atlas, copy]).sharedWith)
        XCTAssertEqual(logs.compared(for: atlas, with: [atlas, namesake]).sharedWith, namesake.path)
        let unnamed = app("", "One", "/Applications/One.app")
        XCTAssertNil(cache.compared(for: unnamed, with: [unnamed, app("", "Two", "/Applications/Two.app")]).sharedWith)
    }
}
