// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// Settings → "Only show what would be cleaned" (SPEC-001 REQ-SAF-04): off by
/// default; when on, Clean becomes Check, runs every check, moves nothing, records no history
/// and offers no Undo. It applies to System Junk and Large Files.
@MainActor
final class DryRunTests: XCTestCase {
    private let movie = ScanItem(
        path: URL(filePath: "/Users/test/Movies/Holiday.mov"), size: 2_000_000_000, category: .largeOldFiles,
        modifiedAt: Date(timeIntervalSince1970: 1_800_000_000)
    )

    private func fixture(dryRun: Bool = true) -> JunkFixture {
        JunkFixture(
            items: JunkFixture.defaultItems + [movie],
            preferences: InMemoryPreferencesStore(dryRun: dryRun)
        )
    }

    func testOffByDefaultAndRemembered() throws {
        let fixture = JunkFixture()
        let model = try fixture.makeModel()
        XCTAssertFalse(model.isDryRun)
        XCTAssertEqual(model.session.cleanActionTitle, model.session.cleanActionTitle(dryRun: false))

        model.settings.setDryRun(true)

        XCTAssertTrue(model.isDryRun)
        XCTAssertTrue(fixture.preferences.dryRun)
        XCTAssertTrue(try JunkFixture(preferences: fixture.preferences).makeModel().isDryRun)
    }

    func testCleanBecomesCheck() throws {
        let model = try fixture().makeModel()
        XCTAssertNotEqual(model.session.cleanActionTitle(dryRun: true), model.session.cleanActionTitle(dryRun: false))
        XCTAssertEqual(model.session.cleanActionTitle, model.session.cleanActionTitle(dryRun: true))
        XCTAssertEqual(model.session.moveFilesActionTitle, model.session.cleanActionTitle(dryRun: true))
        XCTAssertTrue(model.session.cleanTitle(size: "4 GB").contains("4 GB"))
    }

    func testCheckingJunkNeedsNoConfirmationAndMovesNothing() async throws {
        let fixture = fixture()
        let model = try fixture.makeModel()
        await model.smartScan.scan()
        let found = model.cleanup.junkItems

        model.cleanup.requestCleanJunk()
        XCTAssertNil(model.pendingConfirmation, "a check changes nothing, so it needs no question")
        await model.cleanup.cleanSelectedJunk()

        XCTAssertEqual(fixture.trash.calls.moved, [])
        XCTAssertEqual(try fixture.history.operations(), [])
        XCTAssertEqual(model.cleanup.junkItems, found)
        guard case .finished(let operation) = model.cleanPhase else { return XCTFail("expected a check result") }
        XCTAssertTrue(operation.dryRun)
        XCTAssertFalse(operation.isUndoable)
        XCTAssertGreaterThan(operation.results.filter { $0.skipReason == .dryRun }.count, 0)
    }

    func testCheckingLargeFilesMovesNothing() async throws {
        let fixture = fixture()
        let model = try fixture.makeModel()
        await model.smartScan.scan()
        model.largeFiles.fileSelection = [try XCTUnwrap(model.largeFiles.files.first { $0.name == "Holiday.mov" }).id]

        model.largeFiles.requestMoveFilesToTrash()
        XCTAssertNil(model.pendingConfirmation)
        await model.largeFiles.moveSelectedFilesToTrash()

        XCTAssertEqual(fixture.trash.calls.moved, [])
        XCTAssertEqual(model.largeFiles.files.map(\.name), ["Holiday.mov"])
        guard case .finished(let operation) = model.cleanPhase else { return XCTFail("expected a check result") }
        XCTAssertTrue(operation.dryRun)
    }

    func testTurningItOffCleansForRealAgain() async throws {
        let fixture = fixture()
        let model = try fixture.makeModel()
        await model.smartScan.scan()
        model.settings.setDryRun(false)

        model.cleanup.requestCleanJunk()
        XCTAssertNotNil(model.pendingConfirmation)
        await model.cleanup.cleanSelectedJunk()

        XCTAssertFalse(fixture.trash.calls.moved.isEmpty)
    }
}
