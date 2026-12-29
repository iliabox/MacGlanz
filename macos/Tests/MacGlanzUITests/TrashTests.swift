// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-004 REQ-JNK-05: MacGlanz never empties the Trash. It shows the Trash
/// size and opens the Trash in Finder, where macOS empties it.
@MainActor
final class TrashTests: XCTestCase {
    /// The window looks at the Trash again every 30 seconds, which walks all of it. While another
    /// app is in front nobody is looking, and coming back re-checks at once.
    func testThePeriodicCheckLeavesTheTrashAloneWhileAnotherAppIsInFront() throws {
        let model = try JunkFixture().makeModel()
        let revision = model.trash.trashRevision

        model.trash.recheckWhileInUse(appIsActive: false)
        XCTAssertEqual(model.trash.trashRevision, revision)

        model.trash.recheckWhileInUse(appIsActive: true)
        XCTAssertGreaterThan(model.trash.trashRevision, revision)
    }

    func testScanShowsTheTrashSize() async throws {
        let fixture = JunkFixture(trashSize: 7_000)
        let model = try fixture.makeModel()
        XCTAssertNil(model.trash.trashSize, "unknown before the first scan")

        await model.smartScan.scan()

        XCTAssertEqual(model.trash.trashSize, 7_000)
    }

    func testCleaningUpdatesTheTrashSize() async throws {
        let fixture = JunkFixture(trashSize: 0)
        let model = try fixture.makeModel()
        await model.smartScan.scan()
        fixture.trashInspector.size = 4_000

        await model.cleanup.cleanSelectedJunk()

        XCTAssertEqual(model.trash.trashSize, 4_000)
    }

    func testAnUnreadableTrashShowsNoSize() async throws {
        let model = try JunkFixture(trashSize: nil).makeModel()

        await model.smartScan.scan()

        XCTAssertNil(model.trash.trashSize)
    }

    func testOpenTrashOnlyOpensItInFinder() throws {
        let fixture = JunkFixture()
        let model = try fixture.makeModel()

        model.trash.openTrash()

        XCTAssertEqual(fixture.trashOpener.openCount, 1)
        XCTAssertTrue(fixture.trash.calls.moved.isEmpty && fixture.trash.calls.restored.isEmpty, "nothing is moved or restored")
    }
}
