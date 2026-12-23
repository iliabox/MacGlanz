// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-009 REQ-PRV-03: recent items clear only after a destructive confirmation, are logged to
/// the audit log, and a failure is shown, not thrown. A stub clearer only — no real defaults.
@MainActor
final class RecentItemsTests: XCTestCase {
    func testClearingAsksFirstWithAnUndoWarningAndThenClears() throws {
        let clearer = StubRecentItemsClearer()
        let fixture = JunkFixture(recentItems: clearer)
        let model = try fixture.makeModel()

        model.privacy.requestClearRecentItems()
        guard let confirmation = model.pendingConfirmation else {
            return XCTFail("clearing recent items must ask first")
        }
        XCTAssertEqual(confirmation.kind, .clearRecentItems)
        XCTAssertTrue(confirmation.isDestructive, "it cannot be undone, so it is destructive")
        XCTAssertTrue(confirmation.message.contains("cannot be undone"))
        XCTAssertEqual(clearer.calls, 0)

        model.confirm(confirmation)

        XCTAssertEqual(clearer.calls, 1)
        XCTAssertNil(model.privacy.recentItemsError)
        let event = fixture.audit.recorded.first { $0.type == .recentItemsCleared }
        XCTAssertEqual(event?.details["result"], "done")
        XCTAssertEqual(event?.details["domains"], "com.apple.recentapps")
    }

    func testAClearingFailureIsShownAndLoggedNotThrown() throws {
        let clearer = StubRecentItemsClearer(fail: true)
        let fixture = JunkFixture(recentItems: clearer)
        let model = try fixture.makeModel()

        model.privacy.requestClearRecentItems()
        model.confirm(model.pendingConfirmation!)

        XCTAssertEqual(clearer.calls, 1)
        XCTAssertNotNil(model.privacy.recentItemsError)
        let event = fixture.audit.recorded.first { $0.type == .recentItemsCleared }
        XCTAssertEqual(event?.details["result"], "failed")
    }

    func testWithoutThePortThereIsNoButtonAndNoConfirmation() {
        let model = AppModel(services: nil) // previews have no services

        XCTAssertFalse(model.privacy.canClearRecentItems)
        model.privacy.requestClearRecentItems()
        XCTAssertNil(model.pendingConfirmation)
    }
}
