// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-003 REQ-SCN-03 through the UI model: a running Smart Scan can be stopped, and the
/// screen goes back to where it was before the scan.
@MainActor
final class ScanCancellationTests: XCTestCase {
    func testStoppingAScanGoesBackToWhereItWas() async throws {
        let blocking = BlockingScanner()
        let model = try JunkFixture(scanner: blocking).makeModel()
        model.startScan()
        let started = await blocking.waitUntilStarted()
        XCTAssertTrue(started)
        XCTAssertTrue(model.isScanning)

        model.stopScan()
        await model.scanTask?.value

        XCTAssertTrue(blocking.sawCancellation)
        XCTAssertEqual(model.scanPhase, .idle)
        XCTAssertTrue(model.cleanup.junkItems.isEmpty)
        XCTAssertTrue(model.scanWarnings.isEmpty, "a stop the user asked for is not a warning")
    }

    func testStopWithoutAScanChangesNothing() throws {
        let model = try JunkFixture().makeModel()

        model.stopScan()

        XCTAssertEqual(model.scanPhase, .idle)
    }

    func testAScanFromTheScanButtonIsMarkedAsStartedByTheUser() async throws {
        let recorder = ContextRecordingScanner()
        let model = try JunkFixture(scanner: recorder).makeModel()

        await model.scan()

        XCTAssertEqual(recorder.contexts.map(\.trigger), [.user])
    }
}
