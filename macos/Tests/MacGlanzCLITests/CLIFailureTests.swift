// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCLI
import MacGlanzClean
import MacGlanzCore
import TestingUtilities
import XCTest

/// SPEC-011 REQ-CLI-07/08: a refusal moves nothing, and a command whose store fails says so with
/// exit code 1 and leaves no "done" line in the audit log. Also the full `health` readings.
final class CLIFailureTests: XCTestCase {
    /// Every store of the agent commands on a full disk.
    private struct FailingStores: AgentPolicyStoring, AgentApprovalBridging, ReportStore {
        private static let full = CocoaError(.fileWriteOutOfSpace)
        var known: [AgentPolicy] = []

        func policies() throws -> [AgentPolicy] { known }
        func add(_ policy: AgentPolicy) throws { throw Self.full }
        func revoke(id: UUID, at date: Date) throws { throw Self.full }
        func activePolicy(id: UUID) throws -> AgentPolicy? { known.first { $0.id == id } }
        func publish(_ request: PendingAgentRequest?) throws { throw Self.full }
        func pending() throws -> PendingAgentRequest? { throw Self.full }
        func decide(_ decision: AgentDecision) throws { throw Self.full }
        func decision(for code: String) -> AgentDecision? { nil }
        func save(_ report: ScanReport) throws -> UUID { throw Self.full }
        func report(id: UUID) throws -> ScanReport? { throw Self.full }
        func reports() throws -> [ScanReport] { throw Self.full }
    }

    private struct Run {
        let code: ExitCode
        let console: SpyConsole
        let audit: SpyAuditLog
        let trash: SpyTrashService
    }

    private func run(
        _ arguments: String..., answers: [String]? = nil, stores: FailingStores? = nil, health: HealthStatus? = nil,
        ignore: any IgnoreListProviding = IgnoreList()
    ) async -> Run {
        let console = SpyConsole(answers: answers)
        let audit = SpyAuditLog()
        let trash = SpyTrashService()
        let app = "/Users/test/Applications/Example.app"
        let files = MockFileStore()
        files.addFile(app, size: 5_000)
        let cleaner = Cleaner.testing(
            trash: trash, history: InMemoryHistoryStore(), fileSystem: files, ignore: ignore, homeDirectory: CLIHarness.home
        )
        let tool = CommandLineTool(services: CLIServices(
            modules: FakeModules(items: []), cleaner: cleaner, history: InMemoryHistoryStore(), console: console,
            readFile: { _ in throw CocoaError(.fileReadNoSuchFile) }, audit: audit,
            policies: stores ?? StubAgentPolicyStore(), approvals: stores ?? StubApprovalBridge(),
            appIndex: StubAppIndex([AppInfo(bundleID: "com.example.App", name: "Example", path: URL(filePath: app), size: 5_000)]),
            leftoverLocator: StubLeftoverLocator([:]), runningApps: SpyRunningApps(), health: health.map { StubHealth($0) },
            reportStore: stores, restrictions: .none, homeDirectory: CLIHarness.home, currentDirectory: CLIHarness.cwd
        ))
        let code = await tool.run(arguments, currentDirectory: CLIHarness.cwd, homeDirectory: CLIHarness.home)
        return Run(code: code, console: console, audit: audit, trash: trash)
    }

    // MARK: - Uninstall asks first

    func testUninstallMovesNothingUnlessTheAnswerIsYes() async {
        for answer in ["n", "", "yep"] {
            let result = await run("uninstall", "com.example.App", answers: [answer])
            XCTAssertEqual(result.code, .failure)
            XCTAssertEqual(result.trash.calls.moved, [], "answer '\(answer)' is not a yes")
            XCTAssertEqual(result.console.questions.count, 1)
        }
        let yes = await run("uninstall", "com.example.App", answers: [" Y "])
        XCTAssertEqual(yes.code, .success)
        XCTAssertEqual(yes.trash.calls.moved.map(\.path), ["/Users/test/Applications/Example.app"])
    }

    func testADamagedIgnoreListIsAFailureThatSaysWhy() async {
        let result = await run("uninstall", "com.example.App", "--yes", ignore: InMemoryIgnoreListStore(isUnreadable: true))

        XCTAssertEqual(result.code, .failure)
        XCTAssertEqual(result.trash.calls.moved, [])
        XCTAssertTrue(result.console.errors.contains("ignore.json"))
    }

    // MARK: - Agent commands

    func testADecisionThatCouldNotBeSavedIsAFailureAndIsNotAudited() async {
        let result = await run("cancel", "GLZ-ABCD", stores: FailingStores())
        XCTAssertEqual(result.code, .failure)
        XCTAssertEqual(result.console.output, "", "must not claim the decision was recorded")
        XCTAssertEqual(result.audit.recorded, [])
    }

    func testAPolicyThatCouldNotBeSavedOrRevokedIsAFailureAndIsNotAudited() async {
        let policy = AgentPolicy(label: "nightly", capBytes: 1_000, createdAt: Date(timeIntervalSince1970: 1))
        let allow = await run("policy", "allow", "--cap", "1GB", stores: FailingStores())
        let revoke = await run("policy", "revoke", policy.id.uuidString, stores: FailingStores(known: [policy]))
        for result in [allow, revoke] {
            XCTAssertEqual(result.code, .failure)
            XCTAssertEqual(result.console.output, "")
            XCTAssertEqual(result.audit.recorded, [])
        }
    }

    func testRevokingAnUnknownPolicyFails() async {
        let badID = await run("policy", "revoke", "nightly")
        XCTAssertEqual(badID.code, .usage)
        let unknown = await run("policy", "revoke", UUID().uuidString)
        XCTAssertEqual(unknown.code, .failure)
        XCTAssertEqual(unknown.audit.recorded, [])
        let empty = await run("policy", "list")
        XCTAssertEqual(empty.code, .success)
        XCTAssertTrue(empty.console.errors.contains("No agent policies yet"), empty.console.errors)
    }

    func testPolicyAndConfigNeedAKnownAction() async {
        for arguments in [["policy"], ["policy", "grant"], ["config"], ["config", "edit"]] {
            let harness = CLIHarness()
            let code = await harness.tool.run(arguments, currentDirectory: CLIHarness.cwd, homeDirectory: CLIHarness.home)
            XCTAssertEqual(code, .usage, "\(arguments)")
        }
    }

    func testCleanStopsWhenTheStoredReportsCannotBeRead() async {
        let result = await run("clean", "--report", UUID().uuidString, "--yes", stores: FailingStores())
        XCTAssertEqual(result.code, .failure)
        XCTAssertTrue(result.console.errors.contains("Could not read the stored reports"), result.console.errors)
        XCTAssertEqual(result.trash.calls.moved, [])
    }

    // MARK: - Health

    private static let fullHealth = HealthStatus(
        osVersion: "26.1", disk: DiskCapacity(total: 1_000, available: 400),
        memory: MemoryStatus(total: 16_000, used: 8_000, pressure: .warning),
        battery: BatteryStatus(chargePercent: 80, isCharging: true, cycleCount: 120, healthPercent: nil),
        smart: DiskSmartStatus(health: "Failing")
    )

    func testHealthPrintsEveryReadingItHas() async {
        let result = await run("health", health: Self.fullHealth)
        XCTAssertEqual(result.code, .success)
        for text in ["macOS 26.1", "Disk:", "pressure warning", "Battery: 80%, charging", "Disk SMART: Failing"] {
            XCTAssertTrue(result.console.output.contains(text), "\(text) missing in: \(result.console.output)")
        }
    }

    func testHealthJSONHasTheReadingsAndLeavesOutUnknownOnes() async throws {
        let result = await run("health", "--json", health: Self.fullHealth)
        XCTAssertEqual(result.code, .success)
        let json = try JSONDecoder().decode(JSONValue.self, from: Data(result.console.output.utf8))
        XCTAssertEqual(json["disk"]?["available"]?.intValue, 400)
        XCTAssertEqual(json["memory"]?["pressure"]?.stringValue, "warning")
        XCTAssertEqual(json["battery"]?["cycleCount"]?.intValue, 120)
        XCTAssertNil(json["battery"]?["healthPercent"])
        XCTAssertEqual(json["smart"]?["health"]?.stringValue, "Failing")
    }

    func testHealthWithoutASourceIsAFailure() async {
        let result = await run("health")
        XCTAssertEqual(result.code, .failure)
        XCTAssertEqual(result.console.output, "")
    }
}
