// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import TestingUtilities
import XCTest

/// The history store on a mock file store: no real file is ever written.
final class FileHistoryStoreTests: XCTestCase {
    private let fileURL = URL(filePath: "/store/history.json", directoryHint: .notDirectory)

    func testRecordsAndReadsOperationsBack() throws {
        let store = MockFileStore()
        let history = FileHistoryStore(fileURL: fileURL, store: store)
        XCTAssertTrue(try history.operations().isEmpty)

        let item = ScanItem(path: URL(filePath: "/Users/test/Library/Caches/a"), size: 10, category: .systemJunk, ruleID: "a.b")
        let operation = CleanOperation(
            startedAt: Date(timeIntervalSince1970: 1_000), finishedAt: Date(timeIntervalSince1970: 1_001),
            dryRun: false, results: [.moved(item, to: URL(filePath: "/Users/test/.Trash/a"))]
        )
        try history.record(operation)
        try history.record(CleanOperation(
            startedAt: Date(timeIntervalSince1970: 1_002), finishedAt: Date(timeIntervalSince1970: 1_003),
            dryRun: false, results: []
        ))

        let reopened = FileHistoryStore(fileURL: fileURL, store: store)
        XCTAssertEqual(try reopened.operations().count, 2)
        XCTAssertEqual(try reopened.operation(id: operation.id), operation)
    }

    func testRecordingDropsOperationsOlderThanTheRetention() throws {
        let history = FileHistoryStore(fileURL: fileURL, store: MockFileStore())
        let day: TimeInterval = 86_400
        func operation(onDay number: Double) -> CleanOperation {
            let time = Date(timeIntervalSince1970: number * day)
            return CleanOperation(startedAt: time, finishedAt: time, dryRun: false, results: [])
        }
        let old = operation(onDay: 0)
        let kept = operation(onDay: 2)
        let new = operation(onDay: 91)

        try history.record(old)
        try history.record(kept)
        try history.record(new)

        XCTAssertEqual(try history.operations().map(\.id), [kept.id, new.id])
    }

    func testMarkUndoneIsSavedAndReadBack() throws {
        let store = MockFileStore()
        let operation = CleanOperation(
            startedAt: Date(timeIntervalSince1970: 1_000), finishedAt: Date(timeIntervalSince1970: 1_001),
            dryRun: false, results: []
        )
        try FileHistoryStore(fileURL: fileURL, store: store).record(operation)

        try FileHistoryStore(fileURL: fileURL, store: store).markUndone(id: operation.id, at: Date(timeIntervalSince1970: 2_000))

        let reopened = try FileHistoryStore(fileURL: fileURL, store: store).operation(id: operation.id)
        XCTAssertEqual(reopened?.undoneAt, Date(timeIntervalSince1970: 2_000))
    }

    func testMarkUndoneOfAnUnknownOperationChangesNothing() throws {
        let store = MockFileStore()
        let history = FileHistoryStore(fileURL: fileURL, store: store)
        let operation = CleanOperation(
            startedAt: Date(timeIntervalSince1970: 1_000), finishedAt: Date(timeIntervalSince1970: 1_001), dryRun: false, results: []
        )
        try history.record(operation)

        try history.markUndone(id: UUID(), at: Date(timeIntervalSince1970: 3_000))

        XCTAssertEqual(try history.operations(), [operation])
    }

    /// History files written before undo was recorded have no `undoneAt`; they must still load.
    func testReadsAHistoryFileWithoutUndoneAt() throws {
        let store = MockFileStore()
        let id = UUID()
        let json = """
        {
          "operations" : [
            {
              "dryRun" : false,
              "finishedAt" : "2026-12-01T10:00:01Z",
              "id" : "\(id.uuidString)",
              "results" : [],
              "startedAt" : "2026-12-01T10:00:00Z"
            }
          ],
          "version" : 1
        }
        """
        try store.write(Data(json.utf8), to: fileURL)

        let operation = try XCTUnwrap(try FileHistoryStore(fileURL: fileURL, store: store).operation(id: id))

        XCTAssertNil(operation.undoneAt)
        XCTAssertFalse(operation.dryRun)
    }
}
