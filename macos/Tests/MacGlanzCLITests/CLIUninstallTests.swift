// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCLI
import MacGlanzClean
import MacGlanzCore
import Synchronization
import TestingUtilities
import XCTest

/// SPEC-011 REQ-CLI-04: `uninstall` keeps the app's own rules (SPEC-007 5A, 6A): Apple and system
/// apps stay, a running app must be quit first.
final class CLIUninstallTests: XCTestCase {
    private struct Run {
        let code: ExitCode
        let console: SpyConsole
        let moved: [String]
    }

    private func uninstall(
        _ app: AppInfo, _ options: String..., running: (any RunningAppControlling)? = SpyRunningApps(), answers: [String]? = nil,
        restrictions: CleanRestrictions = .none
    ) async -> Run {
        let console = SpyConsole(answers: answers)
        let trash = SpyTrashService()
        let files = MockFileStore()
        files.addFile(PathMath.path(of: app.path), size: 10)
        let history = InMemoryHistoryStore()
        let tool = CommandLineTool(services: CLIServices(
            modules: FakeModules(items: []),
            cleaner: Cleaner.testing(
                trash: trash, history: history, fileSystem: files, homeDirectory: CLIHarness.home, restrictions: restrictions
            ),
            history: history, console: console, readFile: { _ in throw CocoaError(.fileReadNoSuchFile) }, audit: NoAuditLog(),
            policies: StubAgentPolicyStore(), approvals: StubApprovalBridge(),
            appIndex: StubAppIndex([app]), leftoverLocator: StubLeftoverLocator([:]), runningApps: running,
            restrictions: restrictions, homeDirectory: CLIHarness.home, currentDirectory: CLIHarness.cwd
        ))
        let code = await tool.run(
            ["uninstall", app.bundleID] + options, currentDirectory: CLIHarness.cwd, homeDirectory: CLIHarness.home
        )
        return Run(code: code, console: console, moved: trash.calls.moved.map { PathMath.path(of: $0) })
    }

    private func app(_ bundleID: String, path: String = "/Applications/Example.app") -> AppInfo {
        AppInfo(bundleID: bundleID, name: "Example", path: URL(filePath: path), size: 10)
    }

    func testAppleAndSystemAppsAreNeverRemoved() async {
        for app in [app("com.apple.dt.Xcode"), app("com.example.App", path: "/System/Applications/Example.app")] {
            let result = await uninstall(app, "--yes")
            XCTAssertEqual(result.code, .failure)
            XCTAssertEqual(result.moved, [])
            XCTAssertTrue(result.console.errors.contains("does not remove it"), result.console.errors)
        }
    }

    func testARunningAppMustBeQuitFirst() async {
        let running = SpyRunningApps(running: ["com.example.App"])

        let refused = await uninstall(app("com.example.App"), "--yes", running: running)

        XCTAssertEqual(refused.code, .failure)
        XCTAssertEqual(refused.moved, [])
        XCTAssertTrue(refused.console.errors.contains("quit it first"), refused.console.errors)
        XCTAssertEqual(running.quitRequests, [], "the command never quits an app itself")

        running.setRunning([])
        let allowed = await uninstall(app("com.example.App"), "--yes", running: running)
        XCTAssertEqual(allowed.code, .success)
        XCTAssertEqual(allowed.moved, ["/Applications/Example.app"])
    }

    func testAnAppOpenedWhileTheQuestionWaitsIsNotMoved() async {
        let result = await uninstall(app("com.example.App"), running: OpensAfterTheFirstCheck(), answers: ["y"])

        XCTAssertEqual(result.console.questions.count, 1)
        XCTAssertEqual(result.code, .failure)
        XCTAssertEqual(result.moved, [])
    }

    func testWithoutTheRunningCheckNothingIsRemoved() async {
        let result = await uninstall(app("com.example.App"), "--yes", running: nil)

        XCTAssertEqual(result.code, .failure)
        XCTAssertEqual(result.moved, [])
    }

    func testUninstallHonoursManagedDryRun() async {
        let result = await uninstall(
            app("com.example.App"), "--yes", restrictions: CleanRestrictions(forceDryRun: true, autoCleanCap: nil)
        )

        XCTAssertEqual(result.code, .failure)
        XCTAssertEqual(result.moved, [])
        XCTAssertTrue(result.console.errors.contains("Dry run enforced by your organization"), result.console.errors)
    }
}

/// Not running at the first check, running at every later one.
private final class OpensAfterTheFirstCheck: RunningAppControlling {
    private let checks = Mutex(0)

    func isRunning(bundleID: String) -> Bool {
        checks.withLock { count in
            count += 1
            return count > 1
        }
    }

    func quit(bundleID: String) {}
}
