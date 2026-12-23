// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-007 REQ-APP-05, read only: the list, Reveal in Finder, and System Settings to change them.
@MainActor
final class LoginItemsTests: XCTestCase {
    private static let sync = LoginItem(
        label: "com.example.sync", program: "/opt/sync", startsAtLogin: true, scope: .currentUser,
        plist: URL(filePath: "/Users/test/Library/LaunchAgents/com.example.sync.plist")
    )
    private static let manual = LoginItem(
        label: "com.example.manual", program: "/opt/manual", startsAtLogin: false, scope: .allUsers,
        plist: URL(filePath: "/Library/LaunchAgents/com.example.manual.plist")
    )

    private func fixture() -> JunkFixture {
        JunkFixture(loginItems: StubLoginItems([Self.sync, Self.manual]))
    }

    func testTheListIsReadWhenAskedAndCountsWhatStartsAtLogin() async throws {
        let fixture = fixture()
        let model = try fixture.makeModel()
        XCTAssertEqual(model.loginItems.loginItems, [])

        await model.loginItems.loadLoginItems()

        XCTAssertEqual(model.loginItems.loginItems, [Self.sync, Self.manual])
        XCTAssertEqual(model.loginItems.loginItemsStartingCount, 1)
    }

    func testRevealAndSettingsOnlyShowThings() async throws {
        let fixture = fixture()
        let model = try fixture.makeModel()
        await model.loginItems.loadLoginItems()

        model.loginItems.revealLoginItem(Self.sync)
        model.loginItems.openLoginItemSettings()

        XCTAssertEqual(fixture.filePresenter.revealed, [[Self.sync.plist]])
        XCTAssertEqual(fixture.loginSettings.opened, 1)
        XCTAssertEqual(fixture.trash.calls.moved, [], "nothing is ever moved from this list")
    }
}
