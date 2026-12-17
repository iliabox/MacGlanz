// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

@testable import MacGlanzCore
import XCTest

final class BuildFlavorTests: XCTestCase {
    func testTheEditionInInfoPlistDecides() {
        XCTAssertTrue(BuildFlavor.isMAS(infoDictionary: ["MacGlanzEdition": "app-store"]))
        XCTAssertFalse(BuildFlavor.isMAS(infoDictionary: ["MacGlanzEdition": "direct"]))
    }

    func testABuildWithoutAnEditionIsTheDirectOne() {
        XCTAssertFalse(BuildFlavor.isMAS(infoDictionary: [:]))
        XCTAssertFalse(BuildFlavor.isMAS(infoDictionary: nil))
    }
}
