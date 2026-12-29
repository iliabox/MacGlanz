// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCLI
import MacGlanzClean
import MacGlanzCore
import TestingUtilities
import XCTest

/// SPEC-011: `duplicates`, `uninstall`, `rules`, `health`, stored report ids for
/// `clean --report <id>` and the `--strict` flag on `scan`.
final class CLINewCommandsTests: XCTestCase {
    private static let cwd = URL(filePath: "/work", directoryHint: .isDirectory)
    private static let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    /// A scanner whose report carries warnings, for `--strict`.
    private struct WarningScanner: Scanning {
        let name = "stub"
        func scan(_ context: ScanContext, progress: @escaping @Sendable (Double) -> Void) async -> ScanReport {
            ScanReport(
                module: "stub", items: [], startedAt: Date(timeIntervalSince1970: 1), finishedAt: Date(timeIntervalSince1970: 2),
                warnings: ["Full Disk Access missing"]
            )
        }
    }

    private struct Modules: ScanModuleProviding {
        var moduleNames: [String] { ["stub"] }
        var defaultScanModules: [String] { moduleNames }
        var defaultPlanModules: [String] { moduleNames }
        func scanner(for module: String, root: URL?) throws -> (any Scanning)? {
            module == "stub" ? WarningScanner() : nil
        }
    }

    private final class Harness {
        let console = SpyConsole(answers: nil)
        let trash = SpyTrashService()
        let history = InMemoryHistoryStore()
        let reports = InMemoryReportStore()
        let finder = StubDuplicateFinder(DuplicateResult(
            groups: [DuplicateGroup(
                hash: "abc", size: 1000,
                original: URL(filePath: "/Users/test/a.txt"),
                copies: [URL(filePath: "/Users/test/b.txt")]
            )],
            warnings: []
        ))
        let apps = StubAppIndex([AppInfo(
            bundleID: "com.example.App", name: "Example", path: URL(filePath: "/Users/test/Applications/Example.app"), size: 5000
        )])
        let leftovers = StubLeftoverLocator([
            "/Users/test/Applications/Example.app": [Leftover(path: URL(filePath: "/Users/test/Library/Caches/com.example.App"), size: 700)]
        ])
        let health = StubHealth(HealthStatus(
            osVersion: "26.0", disk: DiskCapacity(total: 1_000_000_000_000, available: 500_000_000_000), memory: nil, battery: nil
        ))
        let tool: CommandLineTool

        init() {
            let fileSystem = MockFileStore()
            fileSystem.addFile("/Users/test/Applications/Example.app", size: 5000)
            fileSystem.addFile("/Users/test/Library/Caches/com.example.App", size: 700)
            let cleaner = Cleaner.testing(trash: trash, history: history, fileSystem: fileSystem, homeDirectory: home)
            tool = CommandLineTool(services: CLIServices(
                modules: Modules(), cleaner: cleaner, history: history, console: console,
                readFile: { _ in throw CocoaError(.fileReadNoSuchFile) },
                audit: NoAuditLog(), policies: StubAgentPolicyStore(), approvals: StubApprovalBridge(),
                duplicateFinder: finder, appIndex: apps, leftoverLocator: leftovers,
                runningApps: SpyRunningApps(), health: health,
                reportStore: reports,
                loadRules: {
                    try RuleSet(rules: [PathRule(
                        id: "test.cache", summary: "Test cache", safety: .safe,
                        rootPath: "~/Library/Caches", pattern: "**", source: "test.json", homeDirectory: home
                    )])
                },
                ruleFiles: {
                    [("good.json", Data(#"{"rules": []}"#.utf8)), ("bad.json", Data("not json".utf8))]
                }, restrictions: .none,
                homeDirectory: home, currentDirectory: cwd
            ))
        }

        func run(_ arguments: String...) async -> ExitCode {
            await tool.run(arguments, currentDirectory: cwd, homeDirectory: home)
        }
    }

    func testDuplicatesPrintsGroupsAsTableAndJson() async {
        let harness = Harness()
        let code = await harness.run("duplicates")
        XCTAssertEqual(code, .success)
        XCTAssertTrue(harness.console.output.contains("/Users/test/b.txt"), harness.console.output)
        XCTAssertTrue(harness.console.output.contains("1 group"), harness.console.output)
        XCTAssertEqual(harness.finder.calls, 1)

        let json = Harness()
        let jsonCode = await json.run("duplicates", "--json")
        XCTAssertEqual(jsonCode, .success)
        XCTAssertTrue(json.console.output.contains("\"copies\""), json.console.output)
        XCTAssertTrue(json.console.output.contains("\"reclaimableBytes\""), json.console.output)
    }

    func testUninstallListsLeftoversAndYesMovesAppAndLeftovers() async {
        let harness = Harness()
        let code = await harness.run("uninstall", "com.example.App", "--yes")
        XCTAssertEqual(code, .success)
        XCTAssertEqual(
            harness.trash.calls.moved.map { $0.path },
            ["/Users/test/Applications/Example.app", "/Users/test/Library/Caches/com.example.App"]
        )
        XCTAssertTrue(harness.console.output.contains("Undo: macglanz-cli undo"), harness.console.output)
    }

    func testUninstallWithoutYesAndNoTerminalIsAUsageError() async {
        let harness = Harness()
        let code = await harness.run("uninstall", "com.example.App")
        XCTAssertEqual(code, .usage)
        XCTAssertEqual(harness.trash.calls.moved, [])
    }

    func testUninstallUnknownBundleIdIsARuntimeError() async {
        let harness = Harness()
        let code = await harness.run("uninstall", "com.missing.App", "--yes")
        XCTAssertEqual(code, .failure)
        XCTAssertTrue(harness.console.errors.contains("com.missing.App"), harness.console.errors)
    }

    func testRulesListPrintsTheRules() async {
        let harness = Harness()
        let code = await harness.run("rules", "list")
        XCTAssertEqual(code, .success)
        XCTAssertTrue(harness.console.output.contains("test.cache"), harness.console.output)
    }

    func testRulesValidatePrintsPerFileErrorsAndExitsOne() async {
        let harness = Harness()
        let code = await harness.run("rules", "validate")
        XCTAssertEqual(code, .failure)
        XCTAssertTrue(harness.console.errors.contains("bad.json"), harness.console.errors)
        XCTAssertFalse(harness.console.output.contains("All"), harness.console.output)
    }

    func testHealthPrintsTheReadings() async {
        let harness = Harness()
        let code = await harness.run("health")
        XCTAssertEqual(code, .success)
        XCTAssertTrue(harness.console.output.contains("macOS 26.0"), harness.console.output)
        XCTAssertTrue(harness.console.output.contains("Disk:"), harness.console.output)
        XCTAssertEqual(harness.health.calls, 1)
    }

    func testScanStoresTheReportAndCleanReadsItById() async {
        let quiet = QuietHarness()
        let code = await quiet.run("scan", "--module", "stub", "--json")
        XCTAssertEqual(code, .success)
        XCTAssertEqual(quiet.reports.stored.count, 1, "scan stores its report")
        // The id is logged on stderr; `clean --report <id>` resolves it through the store.
        let idText = quiet.console.errors.components(separatedBy: "Report stored as ").last?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        XCTAssertFalse(idText.isEmpty, quiet.console.errors)
        let cleanCode = await quiet.run("clean", "--report", idText, "--yes")
        XCTAssertEqual(cleanCode, .success)
        XCTAssertEqual(quiet.trash.calls.moved.map { $0.path }, ["/Users/test/x"])
    }

    func testScanStrictTurnsWarningsIntoExitOne() async {
        let harness = Harness()
        let code = await harness.run("scan", "--module", "stub")
        XCTAssertEqual(code, .success, "warnings alone are a partial success")
        let strictCode = await harness.run("scan", "--module", "stub", "--strict")
        XCTAssertEqual(strictCode, .failure, "--strict makes warnings exit 1")
        XCTAssertTrue(harness.console.errors.contains("Full Disk Access missing"), harness.console.errors)
    }

    /// A harness whose scanner reports no warnings, so `scan` exits 0.
    private final class QuietHarness {
        let console = SpyConsole(answers: nil)
        let trash = SpyTrashService()
        let history = InMemoryHistoryStore()
        let reports = InMemoryReportStore()
        let tool: CommandLineTool

        init() {
            let fileSystem = MockFileStore()
            fileSystem.addFile("/Users/test/x", size: 10)
            let cleaner = Cleaner.testing(trash: trash, history: history, fileSystem: fileSystem, homeDirectory: home)
            tool = CommandLineTool(services: CLIServices(
                modules: QuietModules(), cleaner: cleaner, history: history, console: console,
                readFile: { _ in throw CocoaError(.fileReadNoSuchFile) },
                audit: NoAuditLog(), policies: StubAgentPolicyStore(), approvals: StubApprovalBridge(),
                reportStore: reports, restrictions: .none, homeDirectory: home, currentDirectory: cwd
            ))
        }

        func run(_ arguments: String...) async -> ExitCode {
            await tool.run(arguments, currentDirectory: cwd, homeDirectory: home)
        }
    }

    private struct QuietModules: ScanModuleProviding {
        var moduleNames: [String] { ["stub"] }
        var defaultScanModules: [String] { moduleNames }
        var defaultPlanModules: [String] { moduleNames }
        func scanner(for module: String, root: URL?) throws -> (any Scanning)? {
            module == "stub" ? StubScanner(items: [CLIJSONFixture.item("/Users/test/x", size: 10)]) : nil
        }
    }

    // MARK: - rules list / validate

    private func rulesTool(
        loadRules: (@Sendable () throws -> RuleSet)? = nil,
        ruleFiles: (@Sendable () throws -> [(name: String, data: Data)])? = nil,
        loadRulesWithPlugins: (@Sendable () throws -> PluginLoadResult)? = nil
    ) -> (tool: CommandLineTool, console: SpyConsole) {
        let console = SpyConsole(answers: nil)
        let cleaner = Cleaner.testing(
            trash: SpyTrashService(), history: InMemoryHistoryStore(), fileSystem: MockFileStore(), homeDirectory: Self.home
        )
        let tool = CommandLineTool(services: CLIServices(
            modules: Modules(), cleaner: cleaner, history: InMemoryHistoryStore(), console: console,
            readFile: { _ in throw CocoaError(.fileReadNoSuchFile) }, audit: NoAuditLog(),
            policies: StubAgentPolicyStore(), approvals: StubApprovalBridge(),
            loadRules: loadRules, ruleFiles: ruleFiles, loadRulesWithPlugins: loadRulesWithPlugins, restrictions: .none,
            homeDirectory: Self.home, currentDirectory: Self.cwd
        ))
        return (tool, console)
    }

    private func run(_ tool: CommandLineTool, _ arguments: String...) async -> ExitCode {
        await tool.run(arguments, currentDirectory: Self.cwd, homeDirectory: Self.home)
    }

    func testRulesListAndValidatePrintJSON() async throws {
        let rule = try PathRule(
            id: "test.cache", summary: "Test cache", safety: .safe,
            rootPath: "~/Library/Caches", pattern: "**", source: "test.json", homeDirectory: Self.home
        )
        let (tool, console) = rulesTool(
            loadRules: { RuleSet(rules: [rule]) },
            ruleFiles: { [("good.json", Data(#"{"rules": []}"#.utf8))] }
        )

        let list = await run(tool, "rules", "list", "--json")
        XCTAssertEqual(list, .success)
        XCTAssertTrue(console.output.contains(#""test.cache""#), console.output)

        let validate = await run(tool, "rules", "validate", "--json")
        XCTAssertEqual(validate, .success)
        XCTAssertTrue(console.output.contains(#""valid""#), console.output)
    }

    func testRulesCommandsReportAMissingConfiguration() async {
        let (tool, _) = rulesTool()

        let list = await run(tool, "rules", "list")
        XCTAssertEqual(list, .failure)
        let validate = await run(tool, "rules", "validate")
        XCTAssertEqual(validate, .failure)
    }

    func testRulesCommandsReportUnreadableSources() async {
        let (tool, console) = rulesTool(
            loadRules: { throw CocoaError(.fileReadNoSuchFile) },
            ruleFiles: { throw CocoaError(.fileReadNoSuchFile) }
        )

        let list = await run(tool, "rules", "list")
        XCTAssertEqual(list, .failure)
        XCTAssertTrue(console.errors.contains("could not be loaded"), console.errors)

        let validate = await run(tool, "rules", "validate")
        XCTAssertEqual(validate, .failure)
        XCTAssertTrue(console.errors.contains("could not be read"), console.errors)
    }

    func testRulesCommandsReportBrokenPluginLoading() async {
        let (tool, console) = rulesTool(loadRulesWithPlugins: { throw CocoaError(.fileReadCorruptFile) })

        let list = await run(tool, "rules", "list")
        XCTAssertEqual(list, .failure)
        let validate = await run(tool, "rules", "validate")
        XCTAssertEqual(validate, .failure)
        XCTAssertEqual(console.errors.components(separatedBy: "could not be loaded").count - 1, 2, console.errors)
    }

    func testRulesValidateLogsPluginWarnings() async {
        let result = PluginLoadResult(
            ruleSet: RuleSet(rules: []), plugins: [], errors: [], warnings: ["rules.d is unreadable"],
            origins: [:], filesLoaded: 0
        )
        let (tool, console) = rulesTool(loadRulesWithPlugins: { result })

        let code = await run(tool, "rules", "validate")
        XCTAssertEqual(code, .success)
        XCTAssertTrue(console.errors.contains("warning: rules.d is unreadable"), console.errors)
    }
}
