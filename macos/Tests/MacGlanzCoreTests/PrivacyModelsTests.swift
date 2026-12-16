// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// The privacy models' computed properties (SPEC-009).
final class PrivacyModelsTests: XCTestCase {
    func testBrowsersCarryTheirBundleIDAndDisplayName() {
        XCTAssertEqual(Browser.allCases.map(\.bundleID), [
            "com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox", "com.microsoft.edgemac"
        ])
        XCTAssertEqual(Browser.allCases.map(\.name), ["Safari", "Google Chrome", "Firefox", "Microsoft Edge"])
    }

    func testBrowserDataItemIDIsTheKindAndSizeSumsTheFiles() {
        let files = [
            Leftover(path: URL(filePath: "/a"), size: 10),
            Leftover(path: URL(filePath: "/b"), size: 15)
        ]
        let item = BrowserDataItem(kind: .cache, files: files, needsFullDiskAccess: true)

        XCTAssertEqual(item.id, .cache)
        XCTAssertEqual(item.size, 25)
        XCTAssertTrue(item.needsFullDiskAccess)
    }

    func testBrowserDataIDIsTheBrowser() {
        let data = BrowserData(browser: .firefox, items: [])
        XCTAssertEqual(data.id, .firefox)
    }

    func testPermissionGrantIDIsTheClient() {
        let grant = PermissionGrant(client: "com.example.app", name: "Example", permissions: [.camera, .microphone])
        XCTAssertEqual(grant.id, "com.example.app")
        XCTAssertEqual(grant.permissions, [.camera, .microphone])
    }
}
