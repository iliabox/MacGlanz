// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import XCTest

/// SPEC-022 REQ-SEC-07: what the managed config allows a clean to do.
final class CleanRestrictionsTests: XCTestCase {
    func testNothingManagedRestrictsNothing() {
        XCTAssertEqual(CleanRestrictions(managed: nil), .none)
        XCTAssertEqual(CleanRestrictions(managed: ManagedConfig()), .none)
        XCTAssertEqual(CleanRestrictions.none.cap(500), 500)
    }

    func testManagedDryRunAndCapAreTaken() {
        let restrictions = CleanRestrictions(managed: ManagedConfig(dryRun: true, autoCleanCapBytes: 100))

        XCTAssertTrue(restrictions.forceDryRun)
        XCTAssertEqual(restrictions.cap(500), 100)
        XCTAssertEqual(restrictions.cap(40), 40, "a cap never raises the limit")
    }

    func testManagedDryRunFalseDoesNotForceAnything() {
        XCTAssertFalse(CleanRestrictions(managed: ManagedConfig(dryRun: false)).forceDryRun)
    }

    func testANegativeCapTakesNothing() {
        XCTAssertEqual(CleanRestrictions(forceDryRun: false, autoCleanCap: -5).cap(500), 0)
    }
}
