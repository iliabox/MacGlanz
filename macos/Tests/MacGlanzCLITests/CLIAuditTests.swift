// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCLI
import MacGlanzClean
import MacGlanzCore
import Synchronization
import TestingUtilities
import XCTest

/// SPEC-014 REQ-AUD-05: `macglanz-cli audit export` writes the log as JSON (stdout or --output) or
/// renders it as PDF through the injected port (--pdf needs --output). Fakes only.
final class CLIAuditTests: XCTestCase {
    private static let cwd = URL(filePath: "/work", directoryHint: .isDirectory)
    private static let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)
    private static let time = Date(timeIntervalSince1970: 1_800_000_000)

    /// A Sendable record of the files the CLI wrote.
    private final class WriteLog: @unchecked Sendable {
        private let state = Mutex<[(data: Data, url: URL)]>([])
        func append(_ item: (data: Data, url: URL)) { state.withLock { $0.append(item) } }
        var all: [(data: Data, url: URL)] { state.withLock { $0 } }
    }

    private final class Harness {
        let console = SpyConsole(answers: nil)
        let audit = SpyAuditLog()
        let renderer = StubAuditReportRenderer()
        private let log: WriteLog
        var written: [(data: Data, url: URL)] { log.all }
        let tool: CommandLineTool

        init(withRenderer: Bool = true, withLog: Bool = true) {
            let fileSystem = MockFileStore()
            let box = WriteLog()
            log = box
            let cleaner = Cleaner.testing(
                trash: SpyTrashService(), history: InMemoryHistoryStore(),
                fileSystem: fileSystem, homeDirectory: CLIAuditTests.home
            )
            tool = CommandLineTool(services: CLIServices(
                modules: FakeModules(items: []), cleaner: cleaner,
                history: InMemoryHistoryStore(), console: console,
                readFile: { _ in throw CocoaError(.fileReadNoSuchFile) },
                audit: audit, policies: StubAgentPolicyStore(), approvals: StubApprovalBridge(),
                clock: MockClock(CLIAuditTests.time),
                auditLog: withLog ? audit : nil,
                reportRenderer: withRenderer ? renderer : nil,
                writeFile: { data, url in box.append((data, url)) },
                appVersion: "9.9-test", restrictions: .none,
                homeDirectory: CLIAuditTests.home, currentDirectory: CLIAuditTests.cwd
            ))
        }

        func run(_ arguments: String...) async -> ExitCode {
            await tool.run(arguments, currentDirectory: CLIAuditTests.cwd, homeDirectory: CLIAuditTests.home)
        }
    }

    func testAuditExportJSONGoesToStdoutWithMetadata() async throws {
        let harness = Harness()
        harness.audit.append(AuditEvent(
            time: CLIAuditTests.time, type: .itemMovedToTrash, actor: .user, details: ["path": "/Users/test/a.log"]
        ))

        let code = await harness.run("audit", "export")

        XCTAssertEqual(code, .success)
        let json = try XCTUnwrap(harness.console.output.data(using: .utf8))
        let report = try JSONDecoder().decode([String: JSONValue].self, from: json)
        XCTAssertEqual(report["appVersion"]?.stringValue, "9.9-test")
        XCTAssertEqual(report["app"]?.stringValue, "MacGlanz")
        let events = try XCTUnwrap(report["events"]?.arrayValue)
        XCTAssertEqual(events.first?["event"]?.stringValue, "item_moved_to_trash")
        XCTAssertEqual(events.first?["details"]?.objectValue?["path"]?.stringValue, "/Users/test/a.log")
    }

    func testAuditExportPDFNeedsAnOutputAndWritesThroughThePort() async {
        let harness = Harness()
        harness.audit.append(AuditEvent(time: CLIAuditTests.time, type: .scanStarted, actor: .schedule))

        let withoutOutput = await harness.run("audit", "export", "--pdf")
        XCTAssertEqual(withoutOutput, .failure)
        XCTAssertTrue(harness.console.errors.contains("--output"))

        let code = await harness.run("audit", "export", "--pdf", "--output", "report.pdf")
        XCTAssertEqual(code, .success)
        let written = harness.written
        XCTAssertEqual(written.count, 1)
        XCTAssertEqual(written.first?.url, URL(filePath: "/work/report.pdf", directoryHint: .notDirectory))
        XCTAssertEqual(written.first?.data, harness.renderer.pdfBytes)
        XCTAssertEqual(harness.renderer.rendered.count, 1)
        XCTAssertEqual(harness.renderer.rendered.first?.appVersion, "9.9-test")
        XCTAssertEqual(harness.renderer.rendered.first?.events.first?.type, .scanStarted)
    }

    func testAuditExportPDFWithoutARendererFailsCleanly() async {
        let harness = Harness(withRenderer: false)
        let code = await harness.run("audit", "export", "--pdf", "--output", "report.pdf")
        XCTAssertEqual(code, .failure)
        XCTAssertTrue(harness.console.errors.contains("--json"))
    }

    func testAuditExportWithoutALogFailsCleanly() async {
        let harness = Harness(withLog: false)
        let code = await harness.run("audit", "export")
        XCTAssertEqual(code, .failure)
        XCTAssertTrue(harness.console.errors.contains("audit log"))
    }
}
