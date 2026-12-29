// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
@testable import MacGlanzUI
import XCTest

/// Counted strings take the form their number needs (REQ-UI-12).
final class PluralTests: XCTestCase {
    func testEnglishTakesTheSingularForOne() {
        XCTAssertEqual(loc("\(1) similar photos"), "1 similar photo")
        XCTAssertEqual(loc("\(2) similar photos"), "2 similar photos")
    }

    func testUkrainianHasThreeForms() throws {
        let path = try XCTUnwrap(Bundle.module.path(forResource: "uk", ofType: "lproj"))
        let ukrainian = try XCTUnwrap(Bundle(path: path))
        let shown = [1, 2, 5, 11, 21, 22].map { count in
            String(localized: "\(count) similar photos", bundle: ukrainian, locale: .showing("uk"))
        }
        XCTAssertEqual(shown, [
            "1 схоже фото", "2 схожі фото", "5 схожих фото", "11 схожих фото", "21 схоже фото", "22 схожі фото"
        ])
    }
}
