// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCLI
import MacGlanzClean
import MacGlanzCore
import TestingUtilities
import XCTest

/// SPEC-019 REQ-RUL-14: `macglanz-cli rules list` shows the source (bundled / plugin path) and
/// `rules validate` also checks the plugin files.
final class CLIRulePluginTests: XCTestCase {
    private static let cwd = URL(filePath: "/work", directoryHint: .isDirectory)
    private static let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)
    private static let bundledDir = URL(filePath: "/bundled/rules", directoryHint: .isDirectory)
    private static let userDir = URL(filePath: "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d",
                                     directoryHint: .isDirectory)

    private final class Harness {
        let console = SpyConsole(answers: nil)
        let store = MockFileStore()
        let tool: CommandLineTool

        init() {
            let bundled = #"{"rules":[{"id":"bundled.one","summary":"Bundled","safety":"safe","rootPath":"/tmp/x","pattern":"**"}]}"#
            store.addFileData("/bundled/rules/core.json", Data(bundled.utf8))
            let cleaner = Cleaner.testing(
                trash: SpyTrashService(), history: InMemoryHistoryStore(), fileSystem: store, homeDirectory: CLIRulePluginTests.home
            )
            // A local copy so the @Sendable closures capture a Sendable value, not self.
            let fileStore = store
            tool = CommandLineTool(services: CLIServices(
                modules: StubModules(), cleaner: cleaner, history: InMemoryHistoryStore(), console: console,
                readFile: { _ in throw CocoaError(.fileReadNoSuchFile) }, audit: NoAuditLog(),
                policies: StubAgentPolicyStore(), approvals: StubApprovalBridge(),
                loadRules: { PluginRuleLoader.load(
                    bundledDirectory: CLIRulePluginTests.bundledDir, pluginDirectories: [CLIRulePluginTests.userDir],
                    fileSystem: fileStore, homeDirectory: CLIRulePluginTests.home
                ).ruleSet },
                loadRulesWithPlugins: { PluginRuleLoader.load(
                    bundledDirectory: CLIRulePluginTests.bundledDir, pluginDirectories: [CLIRulePluginTests.userDir],
                    fileSystem: fileStore, homeDirectory: CLIRulePluginTests.home
                ) }, restrictions: .none,
                homeDirectory: CLIRulePluginTests.home, currentDirectory: CLIRulePluginTests.cwd
            ))
        }

        func run(_ arguments: String...) async -> ExitCode {
            await tool.run(arguments, currentDirectory: CLIRulePluginTests.cwd, homeDirectory: CLIRulePluginTests.home)
        }
    }

    private struct StubModules: ScanModuleProviding {
        var moduleNames: [String] { ["stub"] }
        var defaultScanModules: [String] { moduleNames }
        var defaultPlanModules: [String] { moduleNames }
        func scanner(for module: String, root: URL?) throws -> (any Scanning)? { nil }
    }

    private func pluginJSON(_ id: String) -> Data {
        let json = #"{"rules":[{"id":"\#(id)","summary":"Plugin rule","safety":"safe","rootPath":"/tmp/y","pattern":"**"}],"# +
            #""plugin":{"name":"Pack","version":"1.0","author":"IT"}}"#
        return Data(json.utf8)
    }

    func testRulesListShowsBundledAndPluginOrigins() async {
        let harness = Harness()
        harness.store.addFileData(
            "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d/pack.json", pluginJSON("plugin.one")
        )
        let code = await harness.run("rules", "list")
        XCTAssertEqual(code, .success)
        XCTAssertTrue(harness.console.output.contains("bundled.one"), harness.console.output)
        XCTAssertTrue(harness.console.output.contains("bundled"), harness.console.output)
        XCTAssertTrue(harness.console.output.contains("plugin.one"), harness.console.output)
        XCTAssertTrue(harness.console.output.contains("pack.json"), harness.console.output)

        let json = Harness()
        json.store.addFileData(
            "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d/pack.json", pluginJSON("plugin.one")
        )
        let jsonCode = await json.run("rules", "list", "--json")
        XCTAssertEqual(jsonCode, .success)
        XCTAssertTrue(json.console.output.contains("\"origin\" : \"bundled\""), json.console.output)
        XCTAssertTrue(json.console.output.contains("pack.json"), json.console.output)
    }

    func testRulesValidateChecksPluginFilesAndExitsOneOnABrokenOne() async {
        let harness = Harness()
        harness.store.addFileData(
            "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d/good.json", pluginJSON("plugin.one")
        )
        harness.store.addFileData(
            "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d/bad.json", Data("not json".utf8)
        )
        let code = await harness.run("rules", "validate")
        XCTAssertEqual(code, .failure)
        XCTAssertTrue(harness.console.errors.contains("bad.json"), harness.console.errors)
        XCTAssertFalse(harness.console.output.contains("All"), harness.console.output)
    }

    func testRulesValidateSucceedsWhenAllPluginFilesAreValid() async {
        let harness = Harness()
        harness.store.addFileData(
            "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d/good.json", pluginJSON("plugin.one")
        )
        let code = await harness.run("rules", "validate")
        XCTAssertEqual(code, .success)
        XCTAssertTrue(harness.console.output.contains("All"), harness.console.output)
    }
}
