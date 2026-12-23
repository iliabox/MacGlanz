// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzCLI

/// What `audit export` and `config validate` say when a file cannot be read or written.
final class CLIFileErrorTests: XCTestCase {
    private static let folder = URL(filePath: "/work", directoryHint: .isDirectory)

    private struct UnreadableAudit: AuditLogStore {
        func append(_ event: AuditEvent) {}
        func events() throws -> [AuditEvent] { throw CocoaError(.fileReadCorruptFile) }
        func verify() -> AuditVerification { .valid(lines: 0) }
    }

    private func run(
        _ arguments: [String], console: SpyConsole, auditLog: any AuditLogStore = SpyAuditLog(),
        writeFile: (@Sendable (Data, URL) throws -> Void)? = nil, config: String = "{}"
    ) async -> ExitCode {
        let cleaner = Cleaner.testing(
            trash: SpyTrashService(), history: InMemoryHistoryStore(), fileSystem: MockFileStore(), homeDirectory: Self.folder
        )
        let tool = CommandLineTool(services: CLIServices(
            modules: FakeModules(items: []), cleaner: cleaner, history: InMemoryHistoryStore(), console: console,
            readFile: { _ in Data(config.utf8) }, audit: NoAuditLog(),
            policies: StubAgentPolicyStore(), approvals: StubApprovalBridge(),
            auditLog: auditLog, writeFile: writeFile, restrictions: .none
        ))
        return await tool.run(arguments, currentDirectory: Self.folder, homeDirectory: Self.folder)
    }

    func testAnUnreadableAuditLogFails() async {
        let console = SpyConsole(answers: nil)
        let code = await run(["audit", "export"], console: console, auditLog: UnreadableAudit())
        XCTAssertEqual(code, .failure)
        XCTAssertTrue(console.errors.contains("Could not read the audit log"), console.errors)
    }

    func testAnExportThatCannotBeWrittenFails() async {
        let console = SpyConsole(answers: nil)
        let code = await run(
            ["audit", "export", "--output", "a.json"], console: console,
            writeFile: { _, _ in throw CocoaError(.fileWriteNoPermission) }
        )
        XCTAssertEqual(code, .failure)
        XCTAssertTrue(console.errors.contains("Could not write /work/a.json"), console.errors)
    }

    func testAnExportToAFileNeedsABuildThatWritesFiles() async {
        let console = SpyConsole(answers: nil)
        let code = await run(["audit", "export", "--output", "a.json"], console: console)
        XCTAssertEqual(code, .failure)
        XCTAssertTrue(console.errors.contains("cannot write files"), console.errors)
    }

    func testValidateAnswersInJSONForAGoodAndABadFile() async {
        let good = SpyConsole(answers: nil)
        let accepted = await run(["config", "validate", "--json"], console: good, config: #"{ "dryRun": true }"#)
        XCTAssertEqual(accepted, .success)
        XCTAssertTrue(good.output.contains("\"valid\" : true"), good.output)

        let bad = SpyConsole(answers: nil)
        let refused = await run(["config", "validate", "--json"], console: bad, config: #"{ "nope": 1 }"#)
        XCTAssertEqual(refused, .failure)
        XCTAssertTrue(bad.output.contains("\"valid\" : false"), bad.output)
    }
}
