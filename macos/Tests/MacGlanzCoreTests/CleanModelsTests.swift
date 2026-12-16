// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// The clean models' computed properties (SPEC-001 §4).
final class CleanModelsTests: XCTestCase {
    private static let time = Date(timeIntervalSince1970: 1_800_000_000)

    private func item(_ path: String, _ size: Int64) -> ScanItem {
        ScanItem(path: URL(filePath: path), size: size, category: .systemJunk, discoveredAt: Self.time)
    }

    private func result(_ item: ScanItem, _ status: CleanStatus, _ reason: SkipReason? = nil) -> CleanResult {
        switch status {
        case .movedToTrash: return .moved(item, to: URL(filePath: "/Users/test/.Trash/\(item.path.lastPathComponent)"))
        case .skipped: return .skipped(item, reason ?? .dryRun)
        case .failed: return .failed(item, error: "boom")
        }
    }

    func testCleanResultIDIsTheItemID() {
        let item = item("/a", 10)
        XCTAssertEqual(CleanResult.moved(item, to: URL(filePath: "/t")).id, item.id)
        XCTAssertEqual(CleanResult.skipped(item, .ignored).id, item.id)
        XCTAssertEqual(CleanResult.failed(item, error: "x").id, item.id)
    }

    func testAnOperationHasProblemsWhenAnyResultWasNotMoved() {
        let moved = result(item("/a", 10), .movedToTrash)
        let skipped = result(item("/b", 20), .skipped, .protectedPath)
        let failed = result(item("/c", 30), .failed)

        let clean = CleanOperation(id: UUID(), startedAt: Self.time, finishedAt: Self.time, dryRun: false, results: [moved])
        XCTAssertFalse(clean.hasProblems)
        XCTAssertTrue(clean.isUndoable, "one moved item can be undone")

        for problem in [skipped, failed] {
            let operation = CleanOperation(
                id: UUID(), startedAt: Self.time, finishedAt: Self.time, dryRun: false, results: [moved, problem]
            )
            XCTAssertTrue(operation.hasProblems)
        }
    }

    func testMovedResultsAndFreedBytesCountOnlyTheMovedItems() {
        let operation = CleanOperation(
            id: UUID(), startedAt: Self.time, finishedAt: Self.time, dryRun: false,
            results: [result(item("/a", 10), .movedToTrash), result(item("/b", 20), .skipped, .ignored)]
        )

        XCTAssertEqual(operation.movedResults.count, 1)
        XCTAssertEqual(operation.freedBytes, 10)
        XCTAssertTrue(operation.isUndoable)
        XCTAssertFalse(operation.markedUndone(at: Self.time).isUndoable, "undone once, never again")
        let dryRun = CleanOperation(
            id: UUID(), startedAt: Self.time, finishedAt: Self.time, dryRun: true, results: [result(item("/a", 10), .movedToTrash)]
        )
        XCTAssertFalse(dryRun.isUndoable, "a dry run moved nothing real")
    }
}
