// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// The History screen (SPEC-001 REQ-SAF-05, SPEC-004 REQ-JNK-04 "history entry with Undo"):
/// past cleans newest first, each undoable once.
@MainActor
final class HistoryTests: XCTestCase {
    private func operation(at seconds: TimeInterval, size: Int64) -> CleanOperation {
        let item = JunkFixture.item("/Users/test/Library/Caches/app-\(Int(seconds))", size, "xcode.archives")
        return CleanOperation(
            startedAt: Date(timeIntervalSince1970: seconds), finishedAt: Date(timeIntervalSince1970: seconds + 1),
            dryRun: false, results: [.moved(item, to: URL(filePath: "/test-trash/app-\(Int(seconds))"))]
        )
    }

    func testHistoryListsPastCleansNewestFirst() async throws {
        let fixture = JunkFixture()
        try fixture.history.record(operation(at: 1_000, size: 10))
        try fixture.history.record(operation(at: 3_000, size: 30))
        try fixture.history.record(operation(at: 2_000, size: 20))
        let model = try fixture.makeModel()

        await model.pastCleans.loadHistory()

        XCTAssertEqual(model.pastCleans.history.map(\.freedBytes), [30, 20, 10])
        XCTAssertTrue(model.pastCleans.history.allSatisfy(model.pastCleans.canUndo))
    }

    func testACleanAppearsInHistory() async throws {
        let model = try JunkFixture().makeModel()
        await model.smartScan.scan()

        await model.cleanup.cleanSelectedJunk()

        XCTAssertEqual(model.pastCleans.history.count, 1)
        XCTAssertEqual(model.pastCleans.history.first?.freedBytes, 4_000)
    }

    func testUndoFromHistoryRestoresAndCannotBeRepeated() async throws {
        let fixture = JunkFixture()
        let model = try fixture.makeModel()
        await model.smartScan.scan()
        await model.cleanup.cleanSelectedJunk()
        let cleaned = try XCTUnwrap(model.pastCleans.history.first)

        await model.pastCleans.undo(cleaned.id)
        await model.pastCleans.undo(cleaned.id)

        XCTAssertEqual(fixture.trash.calls.restored.count, 2, "both items of the one clean, once")
        XCTAssertNotNil(model.pastCleans.history.first?.undoneAt)
        XCTAssertFalse(model.pastCleans.canUndo(try XCTUnwrap(model.pastCleans.history.first)))
    }

    func testBannerUndoMarksTheHistoryEntryUndone() async throws {
        let model = try JunkFixture().makeModel()
        await model.smartScan.scan()
        await model.cleanup.cleanSelectedJunk()

        await model.undoLastClean()

        XCTAssertNotNil(model.pastCleans.history.first?.undoneAt)
    }

    func testAnOperationThatMovedNothingCannotBeUndone() throws {
        let model = try JunkFixture().makeModel()
        let empty = CleanOperation(
            startedAt: Date(timeIntervalSince1970: 1_000), finishedAt: Date(timeIntervalSince1970: 1_001),
            dryRun: false, results: []
        )

        XCTAssertFalse(model.pastCleans.canUndo(empty))
    }

    func testUndoDisappearsOnceTheTrashIsEmptied() async throws {
        let fixture = JunkFixture()
        try fixture.history.record(operation(at: 1_000, size: 10))
        let model = try fixture.makeModel()
        await model.pastCleans.loadHistory()
        let recorded = try XCTUnwrap(model.pastCleans.history.first)

        XCTAssertTrue(model.pastCleans.canUndo(recorded))
        fixture.trashInspector.empty()
        XCTAssertFalse(model.pastCleans.canUndo(recorded), "an emptied Trash leaves nothing to put back")
    }

    /// A clean can move ten thousand files. Once the Trash was emptied, finding that out takes a
    /// look for every one of them: it is done while the history loads, off the main thread, and not
    /// again while the rows are drawn.
    func testAnEmptiedCleanIsNotLookedForAgainOnEveryRedraw() async throws {
        let fixture = JunkFixture()
        let results = (0..<100).map { index in
            CleanResult.moved(
                JunkFixture.item("/Users/test/Library/Caches/\(index)", 1, "xcode.archives"),
                to: URL(filePath: "/test-trash/\(index)")
            )
        }
        try fixture.history.record(CleanOperation(
            startedAt: Date(timeIntervalSince1970: 1_000), finishedAt: Date(timeIntervalSince1970: 1_001),
            dryRun: false, results: results
        ))
        let model = try fixture.makeModel()
        fixture.trashInspector.empty()

        await model.pastCleans.loadHistory()
        let afterLoading = fixture.trashInspector.lookups
        let operation = try XCTUnwrap(model.pastCleans.history.first)

        XCTAssertFalse(model.pastCleans.canUndo(operation))
        XCTAssertFalse(model.pastCleans.canUndo(operation))
        XCTAssertEqual(afterLoading, 100)
        XCTAssertEqual(fixture.trashInspector.lookups, afterLoading)
    }

    func testRecheckTrashBumpsTheRevisionSoViewsReevaluate() async throws {
        let fixture = JunkFixture()
        try fixture.history.record(operation(at: 1_000, size: 10))
        let model = try fixture.makeModel()
        await model.pastCleans.loadHistory()
        let revision = model.trash.trashRevision

        fixture.trashInspector.empty()
        model.trash.recheckTrash()

        XCTAssertGreaterThan(model.trash.trashRevision, revision)
        XCTAssertFalse(model.pastCleans.canUndo(try XCTUnwrap(model.pastCleans.history.first)))
    }

    func testActivationNotificationRefreshesDiskUsageAndTrash() async throws {
        let health = StubHealth(HealthStatus(
            osVersion: "26.0", disk: DiskCapacity(total: 1000, available: 400), memory: nil, battery: nil
        ))
        let fixture = JunkFixture(health: health)
        let model = try fixture.makeModel()
        model.trash.startActivationWatcher()
        XCTAssertNil(model.disk.diskInfo)
        let revision = model.trash.trashRevision

        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)

        for _ in 0..<500 {
            if model.disk.diskInfo != nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }

        XCTAssertEqual(model.disk.diskInfo, DiskCapacity(total: 1000, available: 400), "activation re-reads the disk")
        XCTAssertGreaterThan(model.trash.trashRevision, revision, "activation re-checks the Trash")
        XCTAssertGreaterThan(health.calls, 0)
    }
}
