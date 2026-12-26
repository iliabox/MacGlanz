// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import XCTest
@testable import MacGlanzUI

/// SPEC-023 REQ-MAS-03: nothing of a hidden feature shows up on the screens that stay.
final class EditionScreensTests: XCTestCase {
    func testRegularEditionShowsEverything() {
        let edition = EditionFeatures(isMAS: false)

        XCTAssertEqual(edition.summarySections, [.cleanup, .storage, .applications])
        XCTAssertTrue(edition.cleansJunk)
        XCTAssertTrue(edition.hasMenuBarItem)
        XCTAssertTrue(edition.asksForFullDiskAccess)
    }

    func testAppStoreEditionHidesWhatItCannotDo() {
        let edition = EditionFeatures(isMAS: true)

        XCTAssertEqual(edition.summarySections, [.storage])
        XCTAssertFalse(edition.cleansJunk, "no junk cleanup, browser caches or auto-clean")
        XCTAssertFalse(edition.hasMenuBarItem)
        XCTAssertFalse(edition.asksForFullDiskAccess)
    }
}
