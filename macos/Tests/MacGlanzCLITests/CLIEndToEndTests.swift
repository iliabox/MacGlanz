// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCLI
import MacGlanzClean
import MacGlanzCore
import MacGlanzScan
import Synchronization
import TestingUtilities
import XCTest

/// A Trash that really moves items inside the mock store, so the test can assert where files
/// ended up. Fresh instance per test (XCTest builds a new test case per method).
private final class StoreTrashService: TrashService {
    private let store: MockFileStore
    private let homeDirectory: URL
    private let restoredCalls = Mutex<[URL]>([])

    init(store: MockFileStore, homeDirectory: URL) {
        self.store = store
        self.homeDirectory = homeDirectory
    }

    var restored: [URL] { restoredCalls.withLock { $0 } }

    func moveToTrash(_ path: URL) throws -> URL {
        try store.trashItem(at: path)
    }

    @discardableResult
    func restore(_ trashURL: URL, to destination: URL) throws -> URL {
        restoredCalls.withLock { $0.append(destination) }
        return try TrashRestorer.restore(trashURL, to: destination, homeDirectory: homeDirectory, store: store)
    }
}

/// SPEC-011 §3 acceptance criteria on a mock fixture: a junk rule, a mock file tree, a store-backed
/// test Trash: scan → report → dry run → clean → undo. No real file is ever touched.
final class CLIEndToEndTests: XCTestCase {
    private let store = MockFileStore()
    private let history = InMemoryHistoryStore()
    private let cwd = URL(filePath: "/work", directoryHint: .isDirectory)
    private let home = URL(filePath: "/work/home", directoryHint: .isDirectory)
    private let log = URL(filePath: "/work/home/Library/Logs/app.log")
    private let keep = URL(filePath: "/work/home/Documents/keep.txt")
    private let reportURL = URL(filePath: "/work/r.json")

    override func setUpWithError() throws {
        store.addFile("/work/home/Library/Logs/app.log", size: 4096)
        store.addFile("/work/home/Documents/keep.txt", size: 16)
    }

    /// Runs one command with a fresh console; the history is kept between commands.
    private func run(_ arguments: String..., files: [URL: Data] = [:]) async -> (code: ExitCode, console: SpyConsole) {
        let console = SpyConsole()
        let code = await tool(console: console, files: files).run(arguments, currentDirectory: cwd, homeDirectory: home)
        return (code, console)
    }

    private func tool(console: SpyConsole, files: [URL: Data]) -> CommandLineTool {
        let trash = StoreTrashService(store: store, homeDirectory: home)
        let cleaner = Cleaner.testing(trash: trash, history: history, fileSystem: store, homeDirectory: home)
        let rules = RuleSet(rules: [
            // swiftlint:disable:next line_length
            (try? PathRule(id: "logs.app", summary: "App logs", safety: .safe, rootPath: "~/Library/Logs", pattern: "*.log", source: "test", homeDirectory: home))!
        ])
        return CommandLineTool(services: CLIServices(
            modules: ScanModuleCatalog(
                fileSystem: store, ignore: IgnoreList(), homeDirectory: home, workerLimit: 4, loadRules: { _ in rules },
                openFiles: NoOpenFileChecking()
            ),
            cleaner: cleaner, history: history, console: console,
            readFile: { url in
                guard let data = files[url] else { throw CocoaError(.fileReadNoSuchFile) }
                return data
            },
            audit: NoAuditLog(), policies: StubAgentPolicyStore(), approvals: StubApprovalBridge(), restrictions: .none,
            homeDirectory: home, currentDirectory: cwd
        ))
    }

    func testScanCleanAndUndoAFixtureFolder() async throws {
        // REQ-CLI-02/07: stdout parses as a ScanReport, exit 0.
        let scan = await run("scan", "--module", "junk", "--root", "home", "--json")
        XCTAssertEqual(scan.code, .success)
        let reportData = Data(scan.console.output.utf8)
        let report = try CLIJSONFixture.decoder().decode(ScanReport.self, from: reportData)
        XCTAssertEqual(report.items.map { PathMath.path(of: $0.path) }, [PathMath.path(of: log)])

        // REQ-CLI-03: a dry run shows the would-be results and moves nothing.
        let dryRun = await run("clean", "--report", "r.json", "--dry-run", files: [reportURL: reportData])
        XCTAssertEqual(dryRun.code, .success)
        XCTAssertTrue(dryRun.console.output.contains("app.log"), dryRun.console.output)
        XCTAssertTrue(store.exists(log))

        let clean = await run("clean", "--report", "r.json", "--yes", "--json", files: [reportURL: reportData])
        XCTAssertEqual(clean.code, .success)
        XCTAssertFalse(store.exists(log))
        XCTAssertTrue(store.exists(keep))
        let operation = try CLIJSONFixture.decoder().decode(CleanOperation.self, from: Data(clean.console.output.utf8))

        // REQ-CLI-05: undo puts it back.
        let undo = await run("undo", operation.id.uuidString)
        XCTAssertEqual(undo.code, .success)
        XCTAssertTrue(store.exists(log))
    }
}
