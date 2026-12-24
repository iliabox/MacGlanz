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
        model.smartScan.startScan()
        let started = await blocking.waitUntilStarted()
        XCTAssertTrue(started)
        XCTAssertTrue(model.session.isScanning)

        model.smartScan.stopScan()
        await model.smartScan.scanTask?.value

        XCTAssertTrue(blocking.sawCancellation)
        XCTAssertEqual(model.smartScan.scanPhase, .idle)
        XCTAssertTrue(model.cleanup.junkItems.isEmpty)
        XCTAssertTrue(model.scanWarnings.isEmpty, "a stop the user asked for is not a warning")
    }

    func testStopWithoutAScanChangesNothing() throws {
        let model = try JunkFixture().makeModel()

        model.smartScan.stopScan()

        XCTAssertEqual(model.smartScan.scanPhase, .idle)
    }

    func testAScanFromTheScanButtonIsMarkedAsStartedByTheUser() async throws {
        let recorder = ContextRecordingScanner()
        let model = try JunkFixture(scanner: recorder).makeModel()

        await model.smartScan.scan()

        XCTAssertEqual(recorder.contexts.map(\.trigger), [.user])
    }
}
