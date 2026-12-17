// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCLI
import MacGlanzCore
import XCTest

/// SPEC-011 REQ-CLI-05: `macglanz-cli history` and `macglanz-cli undo <op-id>` (SPEC-001 REQ-SAF-05).
final class CLIHistoryTests: XCTestCase {
    private let item = CLIJSONFixture.item("/Users/test/Library/Caches/a", size: 300)

    private func operation(undone: Bool = false) -> CleanOperation {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        return CleanOperation(
            startedAt: date, finishedAt: date, dryRun: false,
            results: [.moved(item, to: URL(filePath: "/test-trash/a"))], undoneAt: undone ? date : nil
        )
    }

    func testHistoryJSONListsOperations() async throws {
        let harness = CLIHarness()
        let recorded = operation()
        try harness.history.record(recorded)

        let code = await harness.run("history", "--json")

        XCTAssertEqual(code, .success)
        let operations = try CLIJSONFixture.decoder().decode([CleanOperation].self, from: Data(harness.console.output.utf8))
        XCTAssertEqual(operations.map(\.id), [recorded.id])
    }

    func testHistoryTableShowsNewestFirstWithUndoneMarked() async throws {
        let harness = CLIHarness()
        let older = operation(undone: true)
        let newer = CleanOperation(
            startedAt: Date(timeIntervalSince1970: 1_900_000_000), finishedAt: Date(timeIntervalSince1970: 1_900_000_000),
            dryRun: false, results: [.moved(item, to: URL(filePath: "/test-trash/b"))]
        )
        try harness.history.record(older)
        try harness.history.record(newer)

        let code = await harness.run("history")

        XCTAssertEqual(code, .success)
        let lines = harness.console.output.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines[0].hasPrefix(newer.id.uuidString), lines[0])
        XCTAssertTrue(lines[1].hasPrefix(older.id.uuidString), lines[1])
        XCTAssertTrue(lines[1].hasSuffix("undone"), lines[1])
        XCTAssertFalse(lines[0].hasSuffix("undone"), lines[0])
    }

    func testEmptyHistorySaysSoOnStderr() async {
        let harness = CLIHarness()
        let code = await harness.run("history")
        XCTAssertEqual(code, .success)
        XCTAssertEqual(harness.console.output, "")
        XCTAssertTrue(harness.console.errors.contains("No clean operations yet."))
    }

    func testUndoRestoresAndMarksTheOperation() async throws {
        let harness = CLIHarness()
        let recorded = operation()
        try harness.history.record(recorded)

        let code = await harness.run("undo", recorded.id.uuidString)

        XCTAssertEqual(code, .success)
        XCTAssertEqual(harness.trash.calls.restored, [item.path])
        XCTAssertNotNil(try harness.history.operation(id: recorded.id)?.undoneAt)
        XCTAssertTrue(harness.console.output.contains("Restored 1 item"), harness.console.output)
    }

    func testUndoUnknownOrAlreadyUndoneFails() async throws {
        let harness = CLIHarness()
        let undone = operation(undone: true)
        try harness.history.record(undone)

        let unknown = await harness.run("undo", UUID().uuidString)
        let again = await harness.run("undo", undone.id.uuidString)

        XCTAssertEqual(unknown, .failure)
        XCTAssertEqual(again, .failure)
        XCTAssertEqual(harness.trash.calls.restored, [])
        XCTAssertTrue(harness.console.errors.contains("is not in the history"), harness.console.errors)
        XCTAssertTrue(harness.console.errors.contains("cannot be undone"), harness.console.errors)
    }
}
