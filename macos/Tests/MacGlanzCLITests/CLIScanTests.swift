// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCLI
import MacGlanzCore
import XCTest

/// SPEC-011 REQ-CLI-01/02/07/08: help, usage errors and `macglanz-cli scan`.
final class CLIScanTests: XCTestCase {
    func testHelpPrintsUsageToStdout() async {
        let harness = CLIHarness()
        let code = await harness.run("--help")
        XCTAssertEqual(code, .success)
        XCTAssertTrue(harness.console.output.contains("macglanz-cli scan"))
        XCTAssertTrue(harness.console.output.contains("macglanz-cli clean"))
        XCTAssertEqual(harness.console.errors, "")
    }

    func testUsageErrorsGoToStderrWithExitTwo() async {
        let harness = CLIHarness()
        let code = await harness.run("frobnicate")
        XCTAssertEqual(code, .usage)
        XCTAssertEqual(harness.console.output, "")
        XCTAssertTrue(harness.console.errors.contains("Unknown command 'frobnicate'."))
        XCTAssertTrue(harness.console.errors.contains("macglanz-cli --help"))
    }

    func testScanJSONIsAScanReportOnStdout() async throws {
        let item = CLIJSONFixture.item("/Users/test/Library/Caches/app")
        let harness = CLIHarness(items: [item])

        let code = await harness.run("scan", "--module", "stub", "--json")

        XCTAssertEqual(code, .success)
        let report = try CLIJSONFixture.decoder().decode(ScanReport.self, from: Data(harness.console.output.utf8))
        XCTAssertEqual(report.items.map(\.path), [item.path])
        XCTAssertEqual(report.totalBytes, 1000)
    }

    func testScanPassesRootAndMinimumSize() async {
        let harness = CLIHarness()
        let code = await harness.run("scan", "--module", "recording", "--min-size", "5000")
        XCTAssertEqual(code, .success)
        XCTAssertEqual(harness.modules.recorder.contexts.map(\.minSize), [5000])
        XCTAssertEqual(harness.modules.recorder.contexts.map(\.trigger), [.user])
    }

    func testScanTableListsItemsAndTotal() async {
        let harness = CLIHarness(items: [
            CLIJSONFixture.item("/Users/test/Library/Caches/a", size: 2_000_000),
            CLIJSONFixture.item("/Users/test/Library/Caches/b", size: 1_000_000)
        ])

        let code = await harness.run("scan", "--module", "stub")

        XCTAssertEqual(code, .success)
        let lines = harness.console.output.split(separator: "\n").map(String.init)
        XCTAssertTrue(lines[0].hasSuffix("/Users/test/Library/Caches/a"), lines[0])
        XCTAssertTrue(lines[1].hasSuffix("/Users/test/Library/Caches/b"), lines[1])
        XCTAssertEqual(lines.last, "2 items, 3 MB")
    }

    func testUnknownModuleIsAUsageError() async {
        let harness = CLIHarness()
        let code = await harness.run("scan", "--module", "nope")
        XCTAssertEqual(code, .usage)
        XCTAssertTrue(harness.console.errors.contains("Unknown module 'nope'. Modules: broken, recording, stub."))
    }

    func testModuleThatCannotLoadIsARuntimeError() async {
        let harness = CLIHarness()
        let code = await harness.run("scan", "--module", "broken")
        XCTAssertEqual(code, .failure)
        XCTAssertTrue(harness.console.errors.hasPrefix("macglanz-cli: "), harness.console.errors)
        XCTAssertEqual(harness.console.output, "")
    }
}
