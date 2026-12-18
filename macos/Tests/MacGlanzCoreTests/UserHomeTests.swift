// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import XCTest

@testable import MacGlanzCore

final class UserHomeTests: XCTestCase {
    func testTheRegularEditionKeepsTheSystemAnswer() {
        XCTAssertEqual(UserHome.current(isMAS: false), FileManager.default.homeDirectoryForCurrentUser)
    }

    func testTheAppStoreEditionAsksTheAccountDatabase() {
        let home = UserHome.current(isMAS: true)
        XCTAssertTrue(home.path.hasPrefix("/"))
        XCTAssertEqual(home.lastPathComponent, NSUserName())
    }
}
