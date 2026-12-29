// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCLI
import MacGlanzClean
import MacGlanzCore
import TestingUtilities
import XCTest

/// SPEC-020: `macglanz-cli config show|validate` and the managed lock on `schedule set`.
final class CLIConfigTests: XCTestCase {
    private static let cwd = URL(filePath: "/work", directoryHint: .isDirectory)
    private static let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    /// A managed-config reader stub: fresh instance per test, returns a fixed config.
    private final class StubManagedConfig: ManagedConfigReading {
        let config: ManagedConfig?
        let profileSettings: [ManagedSetting]
        init(_ config: ManagedConfig?, profile: [ManagedSetting] = []) {
            self.config = config
            profileSettings = profile
        }
        func managedConfig() -> ManagedConfig? { config }
        var lastWarning: String? { nil }
    }

    private struct StubModules: ScanModuleProviding {
        var moduleNames: [String] { ["stub"] }
        var defaultScanModules: [String] { moduleNames }
        var defaultPlanModules: [String] { moduleNames }
        func scanner(for module: String, root: URL?) throws -> (any Scanning)? { nil }
    }

    private final class Harness {
        let console = SpyConsole(answers: nil)
        let preferences = InMemoryPreferencesStore()
        let files: [String: Data]
        let tool: CommandLineTool

        init(managed: ManagedConfig?, profile: [ManagedSetting] = [], files: [String: Data] = [:]) {
            self.files = files
            let store = MockFileStore()
            let cleaner = Cleaner.testing(
                trash: SpyTrashService(), history: InMemoryHistoryStore(), fileSystem: store, homeDirectory: CLITestsHome.home
            )
            let prefs = ManagedPreferencesStore(base: preferences, managed: managed)
            tool = CommandLineTool(services: CLIServices(
                modules: StubModules(), cleaner: cleaner, history: InMemoryHistoryStore(), console: console,
                readFile: { url in
                    guard let data = files[url.path] else { throw CocoaError(.fileReadNoSuchFile) }
                    return data
                }, audit: NoAuditLog(),
                policies: StubAgentPolicyStore(), approvals: StubApprovalBridge(),
                preferences: prefs,
                managedConfig: StubManagedConfig(managed, profile: profile), restrictions: .none,
                homeDirectory: CLITestsHome.home, currentDirectory: CLITestsHome.cwd
            ))
        }

        func run(_ arguments: String...) async -> ExitCode {
            await tool.run(arguments, currentDirectory: CLITestsHome.cwd, homeDirectory: CLITestsHome.home)
        }
    }

    /// The shared static paths, reachable from the nested harness.
    private enum CLITestsHome {
        static let cwd = CLIConfigTests.cwd
        static let home = CLIConfigTests.home
    }

    func testConfigShowMarksManagedAndUserKeys() async {
        let harness = Harness(managed: ManagedConfig(dryRun: true, language: .german))
        harness.preferences.setDryRun(false)
        let code = await harness.run("config", "show")
        XCTAssertEqual(code, .success)
        XCTAssertTrue(harness.console.output.contains("dryRun = true (managed)"), harness.console.output)
        XCTAssertTrue(harness.console.output.contains("language = de (managed)"), harness.console.output)
        XCTAssertTrue(harness.console.output.contains("(user)"), harness.console.output)
    }

    func testConfigShowJsonCarriesTheSourcePerKey() async {
        let harness = Harness(managed: ManagedConfig(dryRun: true))
        let code = await harness.run("config", "show", "--json")
        XCTAssertEqual(code, .success)
        XCTAssertTrue(harness.console.output.contains("\"source\" : \"managed\""), harness.console.output)
        XCTAssertTrue(harness.console.output.contains("\"key\" : \"dryRun\""), harness.console.output)
    }

    func testConfigShowSaysWhichKeysAProfilePins() async {
        let harness = Harness(managed: ManagedConfig(dryRun: true, language: .german), profile: [.language])
        let code = await harness.run("config", "show")
        XCTAssertEqual(code, .success)
        XCTAssertTrue(harness.console.output.contains("dryRun = true (managed)"), harness.console.output)
        XCTAssertTrue(harness.console.output.contains("language = de (profile)"), harness.console.output)
    }

    func testConfigValidateExitsOneAndNamesTheKey() async {
        let path = "/tmp/managed.json"
        let harness = Harness(managed: nil, files: [path: Data(#"{ "dryRun": true, "dryRunTypo": false }"#.utf8)])
        let code = await harness.run("config", "validate", "--file", path)
        XCTAssertEqual(code, .failure)
        XCTAssertTrue(harness.console.errors.contains("dryRunTypo"), harness.console.errors)
    }

    func testConfigValidateAcceptsAValidFile() async {
        let path = "/tmp/managed.json"
        let harness = Harness(managed: nil, files: [path: Data(#"{ "managed": true, "dryRun": true }"#.utf8)])
        let code = await harness.run("config", "validate", "--file", path)
        XCTAssertEqual(code, .success)
        XCTAssertTrue(harness.console.output.contains("valid"), harness.console.output)
    }

    func testConfigValidateRejectsShredderTrueAsLooseningSafety() async {
        let path = "/tmp/managed.json"
        let harness = Harness(managed: nil, files: [path: Data(#"{ "shredder": true }"#.utf8)])
        let code = await harness.run("config", "validate", "--file", path)
        XCTAssertEqual(code, .failure)
        XCTAssertTrue(harness.console.errors.contains("shredder"), harness.console.errors)
    }

    func testScheduleSetOnAManagedScheduleExitsOne() async {
        let harness = Harness(managed: ManagedConfig(schedule: ManagedSchedule(frequency: .daily, autoClean: false)))
        let code = await harness.run("schedule", "set", "--every", "1d")
        XCTAssertEqual(code, .failure)
        XCTAssertTrue(harness.console.errors.contains("managed by your organization"), harness.console.errors)
    }

    func testScheduleSetWorksWhenTheScheduleIsNotManaged() async {
        let harness = Harness(managed: ManagedConfig(dryRun: true))
        let code = await harness.run("schedule", "set", "--every", "1d")
        XCTAssertEqual(code, .success)
        XCTAssertEqual(harness.preferences.schedule.frequency, .daily)
    }
}
