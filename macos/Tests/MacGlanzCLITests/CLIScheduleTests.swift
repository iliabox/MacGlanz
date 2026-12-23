// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCLI
import MacGlanzClean
import MacGlanzCore
import TestingUtilities
import XCTest

/// SPEC-013 REQ-AUT-02: `macglanz-cli schedule set --every 1d --launchd` installs a per-user launchd
/// job through the injected port, `remove` unloads and forgets it, `status` reports both.
/// Fakes only — no real launchd, no real preferences.
final class CLIScheduleTests: XCTestCase {
    private static let cwd = URL(filePath: "/work", directoryHint: .isDirectory)
    private static let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    private final class Harness {
        let console = SpyConsole(answers: nil)
        let preferences = InMemoryPreferencesStore()
        let launchd: StubLaunchdJobManager
        let audit = SpyAuditLog()
        let tool: CommandLineTool

        init(withLaunchd: Bool = true, launchd: StubLaunchdJobManager = StubLaunchdJobManager()) {
            self.launchd = launchd
            let fileSystem = MockFileStore()
            let cleaner = Cleaner.testing(
                trash: SpyTrashService(), history: InMemoryHistoryStore(),
                fileSystem: fileSystem, homeDirectory: CLIScheduleTests.home
            )
            tool = CommandLineTool(services: CLIServices(
                modules: FakeModules(items: []), cleaner: cleaner,
                history: InMemoryHistoryStore(), console: console,
                readFile: { _ in throw CocoaError(.fileReadNoSuchFile) },
                audit: audit, policies: StubAgentPolicyStore(), approvals: StubApprovalBridge(),
                clock: MockClock(Date(timeIntervalSince1970: 1_800_000_000)),
                preferences: preferences, restrictions: .none,
                launchdJobs: withLaunchd ? launchd : nil,
                programPath: "/usr/local/bin/macglanz-cli",
                homeDirectory: CLIScheduleTests.home, currentDirectory: CLIScheduleTests.cwd
            ))
        }

        func run(_ arguments: String...) async -> ExitCode {
            await tool.run(arguments, currentDirectory: CLIScheduleTests.cwd, homeDirectory: CLIScheduleTests.home)
        }
    }

    func testSetWithLaunchdInstallsTheJobAndStoresDaily() async {
        let harness = Harness()

        let code = await harness.run("schedule", "set", "--every", "1d", "--launchd")

        XCTAssertEqual(code, .success)
        XCTAssertEqual(harness.preferences.schedule.frequency, .daily)
        let job = harness.launchd.installed.first
        XCTAssertEqual(job?.label, "dev.aistra.macglanz.scan")
        XCTAssertEqual(job?.programArguments, ["/usr/local/bin/macglanz-cli", "scan"])
        XCTAssertEqual(job?.startInterval, 86_400)
        XCTAssertTrue(harness.console.output.contains("plist installed"))
        XCTAssertTrue(harness.audit.recorded.contains { $0.type == .settingsChanged && $0.details["setting"] == "schedule" })
    }

    func testSetWithoutLaunchdOnlyStoresTheSchedule() async {
        let harness = Harness()

        let code = await harness.run("schedule", "set", "--every", "7d")

        XCTAssertEqual(code, .success)
        XCTAssertEqual(harness.preferences.schedule.frequency, .weekly)
        XCTAssertTrue(harness.launchd.installed.isEmpty)
        XCTAssertTrue(harness.console.output.contains("no plist"), "status line still printed")
    }

    func testSetWithLaunchdInABuildWithoutLaunchdFailsCleanly() async {
        let harness = Harness(withLaunchd: false)

        let code = await harness.run("schedule", "set", "--every", "1d", "--launchd")

        XCTAssertEqual(code, .failure)
        XCTAssertTrue(harness.console.errors.contains("not available in this build"))
        XCTAssertEqual(harness.preferences.schedule.frequency, .off, "a failed command changes nothing")
        XCTAssertTrue(harness.audit.recorded.isEmpty)
    }

    /// The app knows only daily and weekly: "done" for 6h would promise scans that never run.
    func testACustomIntervalWithoutLaunchdIsRefusedAndChangesNothing() async {
        let harness = Harness()

        let code = await harness.run("schedule", "set", "--every", "6h")

        XCTAssertEqual(code, .usage)
        XCTAssertTrue(harness.console.errors.contains("--launchd"), harness.console.errors)
        XCTAssertFalse(harness.console.output.contains("done"))
        XCTAssertEqual(harness.preferences.schedule.frequency, .off)
        XCTAssertTrue(harness.audit.recorded.isEmpty)
    }

    func testTheLaunchdHintIsNotGivenWhereLaunchdIsMissing() async {
        let harness = Harness(withLaunchd: false)

        let code = await harness.run("schedule", "set", "--every", "6h")

        XCTAssertEqual(code, .usage)
        XCTAssertTrue(harness.console.errors.contains("weekly (7d)"), harness.console.errors)
        XCTAssertFalse(harness.console.errors.contains("add --launchd"), harness.console.errors)
    }

    func testACustomIntervalWithLaunchdSaysTheAppScheduleIsUnchanged() async {
        let harness = Harness()

        let code = await harness.run("schedule", "set", "--every", "6h", "--launchd")

        XCTAssertEqual(code, .success)
        XCTAssertEqual(harness.launchd.installed.first?.startInterval, 21_600)
        XCTAssertTrue(harness.console.output.contains("in-app schedule is unchanged"), harness.console.output)
    }

    func testAFailedInstallLeavesTheScheduleAlone() async {
        let harness = Harness(launchd: StubLaunchdJobManager(failsToInstall: true))

        let code = await harness.run("schedule", "set", "--every", "1d", "--launchd")

        XCTAssertEqual(code, .failure)
        XCTAssertTrue(harness.console.errors.contains("was not installed"), harness.console.errors)
        XCTAssertEqual(harness.preferences.schedule.frequency, .off)
        XCTAssertTrue(harness.audit.recorded.isEmpty)
    }

    func testRemoveSaysWhenTheJobIsStillThere() async {
        let harness = Harness(launchd: StubLaunchdJobManager(failsToRemove: true))
        _ = await harness.run("schedule", "set", "--every", "1d", "--launchd")

        let code = await harness.run("schedule", "remove")

        XCTAssertEqual(code, .failure)
        XCTAssertTrue(harness.console.errors.contains("could not be removed"), harness.console.errors)
        XCTAssertEqual(harness.preferences.schedule.frequency, .off)
    }

    func testRemoveUnloadsTheJobAndTurnsTheScheduleOff() async {
        let harness = Harness()
        _ = await harness.run("schedule", "set", "--every", "1d", "--launchd")

        let code = await harness.run("schedule", "remove")

        XCTAssertEqual(code, .success)
        XCTAssertEqual(harness.launchd.removed, ["dev.aistra.macglanz.scan"])
        XCTAssertEqual(harness.preferences.schedule.frequency, .off)
    }

    func testStatusReportsJobAndScheduleAsJSON() async throws {
        let harness = Harness()
        _ = await harness.run("schedule", "set", "--every", "12h", "--launchd")

        let code = await harness.run("schedule", "status", "--json")

        XCTAssertEqual(code, .success)
        // The earlier 'set' also wrote text lines to the same console; the JSON starts at '{'.
        let start = try XCTUnwrap(harness.console.output.firstIndex(of: "{"))
        let dto = try JSONDecoder().decode([String: JSONValue].self, from: Data(harness.console.output[start...].utf8))
        XCTAssertEqual(dto["launchdInstalled"]?.boolValue, true)
        XCTAssertEqual(dto["launchdLoaded"]?.boolValue, true)
        XCTAssertEqual(dto["frequency"]?.stringValue, "off", "12h is a custom interval: only the launchd job carries it")
    }
}
