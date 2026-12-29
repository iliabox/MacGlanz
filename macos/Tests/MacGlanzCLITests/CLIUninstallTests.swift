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
        restrictions: CleanRestrictions = .none, others: [AppInfo] = [], leftovers: [Leftover] = []
    ) async -> Run {
        let console = SpyConsole(answers: answers)
        let trash = SpyTrashService()
        let files = MockFileStore()
        files.addFile(PathMath.path(of: app.path), size: 10)
        for leftover in leftovers { files.addFile(PathMath.path(of: leftover.path), size: leftover.size) }
        let history = InMemoryHistoryStore()
        let tool = CommandLineTool(services: CLIServices(
            modules: FakeModules(items: []),
            cleaner: Cleaner.testing(
                trash: trash, history: history, fileSystem: files, homeDirectory: CLIHarness.home, restrictions: restrictions
            ),
            history: history, console: console, readFile: { _ in throw CocoaError(.fileReadNoSuchFile) }, audit: NoAuditLog(),
            policies: StubAgentPolicyStore(), approvals: StubApprovalBridge(),
            appIndex: StubAppIndex([app] + others), leftoverLocator: StubLeftoverLocator([app.id: leftovers]), runningApps: running,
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

    private let caches = Leftover(path: URL(filePath: "/Users/test/Library/Caches/com.example.App"), size: 5)
    private let logs = Leftover(path: URL(filePath: "/Users/test/Library/Logs/Example"), size: 7, match: .name)

    func testWhatOnlyTheNameMatchedStaysUnlessAskedFor() async {
        let kept = await uninstall(app("com.example.App"), "--yes", leftovers: [caches, logs])
        let all = await uninstall(app("com.example.App"), "--yes", "--all-leftovers", leftovers: [caches, logs])

        XCTAssertEqual(kept.moved, ["/Applications/Example.app", "/Users/test/Library/Caches/com.example.App"])
        XCTAssertTrue(kept.console.errors.contains("Logs/Example  (kept: found by name only)"), kept.console.errors)
        XCTAssertTrue(kept.console.errors.contains("--all-leftovers"), kept.console.errors)
        XCTAssertEqual(all.moved.count, 3)
    }

    func testSharedSpaceIsSaidAndNotPromised() async {
        let shared = Leftover(path: URL(filePath: "/Users/test/Library/Caches/com.example.App"), size: 5000, freeableSize: 0)
        let cloned = AppInfo(
            bundleID: "com.example.App", name: "Example", path: URL(filePath: "/Applications/Example.app"), size: 9000,
            freeableSize: 100
        )

        let result = await uninstall(cloned, answers: ["n"], leftovers: [shared])

        XCTAssertTrue(result.console.errors.contains("(sure to free only 100 bytes)"), result.console.errors)
        XCTAssertTrue(result.console.errors.contains("(sure to free only Zero kB)"), result.console.errors)
        XCTAssertTrue(result.console.questions.joined().contains("(100 bytes)"), result.console.questions.joined())
    }

    func testASecondCopyOfTheAppKeepsTheSharedFiles() async {
        let copy = app("com.example.App", path: "/Applications/Example 2.app")

        let result = await uninstall(app("com.example.App"), "--yes", others: [copy], leftovers: [caches, logs])

        XCTAssertEqual(result.moved, ["/Applications/Example.app"])
        XCTAssertTrue(result.console.errors.contains("kept: also used by /Applications/Example 2.app"), result.console.errors)
    }

    func testAnotherAppWithTheSameNameKeepsWhatIsNamedAfterIt() async {
        let namesake = app("org.other.Example", path: "/Applications/Other/Example.app")

        let result = await uninstall(app("com.example.App"), "--yes", others: [namesake], leftovers: [caches, logs])

        XCTAssertEqual(result.moved, ["/Applications/Example.app", "/Users/test/Library/Caches/com.example.App"])
        XCTAssertTrue(result.console.errors.contains("also used by /Applications/Other/Example.app"), result.console.errors)
    }

    func testTheQuestionCountsOnlyWhatWillBeMoved() async {
        let result = await uninstall(app("com.example.App"), answers: ["n"], leftovers: [caches, logs])

        XCTAssertTrue(result.console.questions.first?.contains("(15 bytes)") ?? false, "\(result.console.questions)")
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
