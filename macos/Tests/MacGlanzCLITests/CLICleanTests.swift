// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCLI
import MacGlanzCore
import XCTest

/// SPEC-011 REQ-CLI-03/07/08: `macglanz-cli clean --report`, Trash-first and confirmed (SPEC-001).
final class CLICleanTests: XCTestCase {
    private let reportURL = URL(filePath: "/work/r.json")
    private let first = CLIJSONFixture.item("/Users/test/Library/Caches/a", size: 300)
    private let second = CLIJSONFixture.item("/Users/test/Library/Caches/b", size: 700)

    private func harness(answers: [String]? = nil, failing: Set<URL> = []) throws -> CLIHarness {
        let report = ScanReport(
            module: "junk", items: [first, second],
            startedAt: Date(timeIntervalSince1970: 1_000), finishedAt: Date(timeIntervalSince1970: 1_010)
        )
        return CLIHarness(
            files: [reportURL: try CLIJSONFixture.encode(report)], answers: answers, existing: [first, second],
            failing: failing
        )
    }

    func testDryRunMovesNothingAndPrintsTheWouldBeOperation() async throws {
        let harness = try harness()

        let code = await harness.run("clean", "--report", "r.json", "--dry-run", "--json")

        XCTAssertEqual(code, .success)
        XCTAssertEqual(harness.trash.calls.moved, [])
        XCTAssertEqual(try harness.history.operations(), [])
        let operation = try CLIJSONFixture.decoder().decode(CleanOperation.self, from: Data(harness.console.output.utf8))
        XCTAssertTrue(operation.dryRun)
        XCTAssertEqual(operation.results.map(\.skipReason), [.dryRun, .dryRun])
    }

    func testYesMovesToTheTrashAndRecordsHistory() async throws {
        let harness = try harness()

        let code = await harness.run("clean", "--report", "r.json", "--yes")

        XCTAssertEqual(code, .success)
        XCTAssertEqual(harness.trash.calls.moved, [first.path, second.path])
        let operation = try XCTUnwrap(try harness.history.operations().first)
        XCTAssertTrue(harness.console.output.contains("Moved 2 items"), harness.console.output)
        XCTAssertTrue(harness.console.output.contains("macglanz-cli undo \(operation.id.uuidString)"), harness.console.output)
    }

    func testWithoutYesAScriptGetsAUsageErrorAndNothingMoves() async throws {
        let harness = try harness()
        let code = await harness.run("clean", "--report", "r.json")
        XCTAssertEqual(code, .usage)
        XCTAssertEqual(harness.trash.calls.moved, [])
        XCTAssertTrue(harness.console.errors.contains("--yes"), harness.console.errors)
    }

    func testInteractiveYesMoves() async throws {
        let harness = try harness(answers: ["y"])

        let code = await harness.run("clean", "--report", "r.json")

        XCTAssertEqual(code, .success)
        XCTAssertEqual(harness.trash.calls.moved.count, 2)
        XCTAssertEqual(harness.console.questions.count, 1)
        XCTAssertTrue(harness.console.questions[0].contains("Move 2 items"), harness.console.questions[0])
        XCTAssertFalse(harness.console.output.contains("Move 2 items?"), "questions never go to stdout")
    }

    func testInteractiveNoMovesNothing() async throws {
        for answer in ["n", "", "maybe"] {
            let harness = try harness(answers: [answer])
            let code = await harness.run("clean", "--report", "r.json")
            XCTAssertEqual(code, .failure, answer)
            XCTAssertEqual(harness.trash.calls.moved, [], answer)
            XCTAssertTrue(harness.console.errors.contains("Nothing was moved."), answer)
        }
    }

    func testAFailedItemMeansExitOne() async throws {
        let harness = try harness(failing: [second.path])
        let code = await harness.run("clean", "--report", "r.json", "--yes")
        XCTAssertEqual(code, .failure)
        XCTAssertEqual(harness.trash.calls.moved, [first.path])
        XCTAssertTrue(harness.console.output.contains("failed"), harness.console.output)
    }

    func testUnreadableReportIsARuntimeError() async {
        let harness = CLIHarness(files: [URL(filePath: "/work/bad.json"): Data("{".utf8)])
        let missing = await harness.run("clean", "--report", "missing.json", "--yes")
        let broken = await harness.run("clean", "--report", "bad.json", "--yes")
        XCTAssertEqual(missing, .failure)
        XCTAssertEqual(broken, .failure)
        XCTAssertEqual(harness.trash.calls.moved, [])
        XCTAssertTrue(harness.console.errors.contains("Could not read the report /work/missing.json"), harness.console.errors)
    }

    func testEmptyReportHasNothingToDo() async throws {
        let empty = ScanReport(
            module: "junk", items: [], startedAt: Date(timeIntervalSince1970: 1_000),
            finishedAt: Date(timeIntervalSince1970: 1_010)
        )
        let harness = CLIHarness(files: [reportURL: try CLIJSONFixture.encode(empty)])
        let code = await harness.run("clean", "--report", "r.json", "--yes")
        XCTAssertEqual(code, .success)
        XCTAssertEqual(try harness.history.operations(), [])
        XCTAssertTrue(harness.console.errors.contains("The report lists nothing to clean."))
    }

    func testAlert6_CLICleanHonoursManagedDryRun() async throws {
        let report = ScanReport(
            module: "junk", items: [first, second],
            startedAt: Date(timeIntervalSince1970: 1_000), finishedAt: Date(timeIntervalSince1970: 1_010)
        )
        let harness = CLIHarness(
            files: [reportURL: try CLIJSONFixture.encode(report)], existing: [first, second],
            restrictions: CleanRestrictions(forceDryRun: true, autoCleanCap: nil)
        )

        let code = await harness.run("clean", "--report", "r.json", "--yes")

        XCTAssertEqual(code, .failure)
        XCTAssertEqual(harness.trash.calls.moved, [])
        XCTAssertTrue(harness.console.errors.contains("Dry run enforced by your organization"), harness.console.errors)
    }

    func testManagedDryRunStillAllowsAnExplicitDryRun() async throws {
        let report = ScanReport(
            module: "junk", items: [first], startedAt: Date(timeIntervalSince1970: 1_000),
            finishedAt: Date(timeIntervalSince1970: 1_010)
        )
        let harness = CLIHarness(
            files: [reportURL: try CLIJSONFixture.encode(report)], existing: [first],
            restrictions: CleanRestrictions(forceDryRun: true, autoCleanCap: nil)
        )

        let code = await harness.run("clean", "--report", "r.json", "--dry-run")

        XCTAssertEqual(code, .success)
        XCTAssertEqual(harness.trash.calls.moved, [])
    }
}
