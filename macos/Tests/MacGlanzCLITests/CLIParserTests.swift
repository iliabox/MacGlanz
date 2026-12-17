// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCLI
import XCTest

/// SPEC-011 REQ-CLI-01/02/03/05/07: hand-rolled argument parsing, no dependency.
final class CLIParserTests: XCTestCase {
    private let cwd = URL(filePath: "/work", directoryHint: .isDirectory)
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    private func parse(_ arguments: String...) throws -> CLICommand {
        try CLIParser.parse(arguments, currentDirectory: cwd, homeDirectory: home)
    }

    private func usageError(_ arguments: String...) -> String? {
        do {
            _ = try CLIParser.parse(arguments, currentDirectory: cwd, homeDirectory: home)
            return nil
        } catch {
            return error.message
        }
    }

    func testNoArgumentsAndHelpShowUsage() throws {
        XCTAssertEqual(try parse(), .help)
        XCTAssertEqual(try parse("help"), .help)
        XCTAssertEqual(try parse("--help"), .help)
        XCTAssertEqual(try parse("-h"), .help)
    }

    func testScanDefaultsToEveryModule() throws {
        XCTAssertEqual(try parse("scan"), .scan(ScanOptions(module: ScanOptions.allModules, root: nil, minSize: 0, json: false)))
    }

    func testScanReadsEveryOption() throws {
        let command = try parse("scan", "--module", "junk", "--root", "fixture", "--min-size", "4096", "--json")
        let root = URL(filePath: "/work/fixture", directoryHint: .isDirectory)
        XCTAssertEqual(command, .scan(ScanOptions(module: "junk", root: root, minSize: 4096, json: true)))
    }

    /// SPEC-021 REQ-TMP-07: `scan --tmp` selects the temporary-files module.
    func testScanTmpFlagSelectsTheTmpModule() throws {
        XCTAssertEqual(try parse("scan", "--tmp"), .scan(ScanOptions(module: ScanOptions.tmpModule, root: nil, minSize: 0, json: false)))
    }

    func testAbsoluteAndHomePathsAreKept() throws {
        guard case .scan(let options) = try parse("scan", "--root", "/Volumes/Data/") else {
            return XCTFail("expected scan")
        }
        XCTAssertEqual(options.root?.path(percentEncoded: false), "/Volumes/Data/")
        guard case .scan(let home) = try parse("scan", "--root", "~/Downloads") else {
            return XCTFail("expected scan")
        }
        XCTAssertEqual(home.root, self.home.appending(path: "Downloads", directoryHint: .isDirectory))
    }

    func testCleanReadsReportFileOrIdAndFlags() throws {
        XCTAssertEqual(
            try parse("clean", "--report", "r.json", "--dry-run"),
            .clean(CleanOptions(report: "r.json", dryRun: true, yes: false, json: false))
        )
        let id = "6F9619FF-8B86-D011-B42D-00C04FC964FF"
        XCTAssertEqual(
            try parse("clean", "--yes", "--json", "--report", id),
            .clean(CleanOptions(report: id, dryRun: false, yes: true, json: true))
        )
    }

    func testScanAcceptsStrict() throws {
        XCTAssertEqual(
            try parse("scan", "--module", "junk", "--strict", "--json"),
            .scan(ScanOptions(module: "junk", root: nil, minSize: 0, json: true, strict: true))
        )
    }

    func testNewCommandsParse() throws {
        XCTAssertEqual(
            try parse("duplicates", "--root", "~/Downloads", "--min-size", "1000", "--json"),
            .duplicates(DuplicatesOptions(root: home.appending(path: "Downloads", directoryHint: .isDirectory), minSize: 1000, json: true))
        )
        XCTAssertEqual(
            try parse("uninstall", "com.example.App", "--yes"),
            .uninstall(UninstallOptions(bundleID: "com.example.App", yes: true, json: false))
        )
        XCTAssertEqual(try parse("rules", "list"), .rules(.list(json: false)))
        XCTAssertEqual(try parse("rules", "validate", "--json"), .rules(.validate(json: true)))
        XCTAssertEqual(try parse("health"), .health(json: false))
        XCTAssertEqual(try parse("health", "--json"), .health(json: true))
    }

    func testHistoryAndUndo() throws {
        let id = try XCTUnwrap(UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF"))
        XCTAssertEqual(try parse("history"), .history(json: false))
        XCTAssertEqual(try parse("history", "--json"), .history(json: true))
        XCTAssertEqual(try parse("undo", id.uuidString.lowercased()), .undo(operationID: id, json: false))
        XCTAssertEqual(try parse("undo", id.uuidString, "--json"), .undo(operationID: id, json: true))
    }

    func testUsageErrors() {
        XCTAssertEqual(usageError("frobnicate"), "Unknown command 'frobnicate'.")
        XCTAssertEqual(usageError("scan", "--bogus"), "Unknown option '--bogus' for 'scan'.")
        XCTAssertEqual(usageError("scan", "--module"), "Option '--module' needs a value.")
        XCTAssertEqual(usageError("scan", "--min-size", "big"), "'--min-size' must be a whole number of bytes, not 'big'.")
        XCTAssertEqual(usageError("scan", "--min-size", "-5"), "'--min-size' must be a whole number of bytes, not '-5'.")
        XCTAssertEqual(usageError("clean"), "'clean' needs --report <file|id>.")
        XCTAssertEqual(usageError("clean", "--report", "r.json", "--dry-run", "--yes"), "Use either --dry-run or --yes, not both.")
        XCTAssertEqual(usageError("undo"), "'undo' needs an operation id (see 'macglanz-cli history').")
        XCTAssertEqual(usageError("undo", "nope"), "'nope' is not an operation id.")
        XCTAssertEqual(usageError("undo", "a", "b"), "Unexpected argument 'b'.")
    }

    func testNewCommandUsageErrors() {
        XCTAssertEqual(usageError("uninstall"), "'uninstall' needs a bundle id, e.g. 'uninstall com.example.App'.")
        XCTAssertEqual(usageError("rules"), "'rules' needs list or validate.")
        XCTAssertEqual(usageError("rules", "frob"), "Unknown 'rules' action 'frob'. Use list or validate.")
        XCTAssertEqual(usageError("duplicates", "--bogus"), "Unknown option '--bogus' for 'duplicates'.")
    }

    func testAuditExportParses() throws {
        XCTAssertEqual(try parse("audit", "export"), .audit(.export(format: .json, output: nil)))
        XCTAssertEqual(try parse("audit", "export", "--json"), .audit(.export(format: .json, output: nil)))
        XCTAssertEqual(
            try parse("audit", "export", "--pdf", "--output", "report.pdf"),
            .audit(.export(format: .pdf, output: URL(filePath: "/work/report.pdf", directoryHint: .notDirectory)))
        )
        XCTAssertEqual(
            try parse("audit", "export", "--output", "~/out.json"),
            .audit(.export(format: .json, output: URL(filePath: "/Users/test/out.json", directoryHint: .notDirectory)))
        )
    }

    func testAuditUsageErrors() {
        XCTAssertEqual(usageError("audit"), "'audit' needs export.")
        XCTAssertEqual(usageError("audit", "frob"), "Unknown 'audit' action 'frob'. Use export.")
        XCTAssertEqual(usageError("audit", "export", "--bogus"), "Unknown option '--bogus' for 'audit'.")
        XCTAssertEqual(usageError("audit", "export", "--output"), "Option '--output' needs a value.")
    }

    func testScheduleParses() throws {
        XCTAssertEqual(try parse("schedule", "set", "--every", "1d"), .schedule(.set(everySeconds: 86_400, launchd: false, json: false)))
        XCTAssertEqual(
            try parse("schedule", "set", "--every", "12h", "--launchd", "--json"),
            .schedule(.set(everySeconds: 43_200, launchd: true, json: true))
        )
        XCTAssertEqual(try parse("schedule", "remove", "--json"), .schedule(.remove(json: true)))
        XCTAssertEqual(try parse("schedule", "status"), .schedule(.status(json: false)))
    }

    func testScheduleUsageErrors() {
        XCTAssertEqual(usageError("schedule"), "'schedule' needs set, remove or status.")
        XCTAssertEqual(usageError("schedule", "frob"), "Unknown 'schedule' action 'frob'. Use set, remove or status.")
        XCTAssertEqual(usageError("schedule", "set"), "'schedule set' needs --every <interval>, e.g. 1d.")
        XCTAssertEqual(usageError("schedule", "set", "--every", "soon"), "'soon' is not an interval: use e.g. 30m, 12h, 1d, 7d.")
        XCTAssertEqual(usageError("schedule", "set", "--every", "0d"), "'0d' is not an interval: use e.g. 30m, 12h, 1d, 7d.")
        XCTAssertEqual(usageError("schedule", "set", "--every", "0.1s"), "'0.1s' is not an interval: use e.g. 30m, 12h, 1d, 7d.")
        XCTAssertEqual(
            usageError("schedule", "set", "--every", "1e30d"), "'1e30d' is not an interval: use e.g. 30m, 12h, 1d, 7d.",
            "too large for an Int: an error, not a crash"
        )
        XCTAssertEqual(usageError("schedule", "set", "--every", "1d", "--bogus"), "Unknown option '--bogus' for 'schedule'.")
    }

    /// Sizes that do not fit in Int64 used to crash the tool.
    func testASizeThatDoesNotFitIsAUsageError() {
        for size in ["1e30GB", "nanGB", "infGB", "-1GB", "99999999999999999999"] {
            XCTAssertEqual(
                usageError("policy", "allow", "--rules", "safe", "--cap", size),
                "'\(size)' is not a size: use bytes or a number with K, M or G, e.g. 10GB."
            )
        }
    }

    func testExitCodes() {
        XCTAssertEqual(ExitCode.success.rawValue, 0)
        XCTAssertEqual(ExitCode.failure.rawValue, 1)
        XCTAssertEqual(ExitCode.usage.rawValue, 2)
    }
}
