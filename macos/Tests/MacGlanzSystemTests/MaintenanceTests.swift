// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzSystem
import Synchronization
import XCTest

/// SPEC-008 REQ-PRF-02/03 with owner decision 1A: MacGlanz runs only allowed commands that
/// need no administrator, through a fake runner here; it never gets root.
final class MaintenanceTests: XCTestCase {
    private final class FakeRunner: ProcessRunning {
        private let calls = Mutex<[AllowedCommand]>([])
        private let result: Result<ProcessOutput, any Error>

        init(_ result: Result<ProcessOutput, any Error>) {
            self.result = result
        }

        var commands: [AllowedCommand] { calls.withLock { $0 } }

        func run(_ command: AllowedCommand) async throws -> ProcessOutput {
            calls.withLock { $0.append(command) }
            return try result.get()
        }
    }

    private struct FakeSpace: PurgeableSpaceReading {
        let bytes: Int64?
        func purgeableBytes() -> Int64? { bytes }
    }

    private func maintenance(_ runner: FakeRunner, purgeable: Int64? = 0) -> Maintenance {
        Maintenance(runner: runner, space: FakeSpace(bytes: purgeable))
    }

    func testTheAllowListIsExactAndNeedsNoAdministrator() {
        XCTAssertEqual(AllowedCommand.verifyStartupDisk.executable, "/usr/sbin/diskutil")
        XCTAssertEqual(AllowedCommand.verifyStartupDisk.arguments, ["verifyVolume", "/"])
        XCTAssertEqual(AllowedCommand.listLocalSnapshots.executable, "/usr/bin/tmutil")
        XCTAssertEqual(AllowedCommand.listLocalSnapshots.arguments, ["listlocalsnapshots", "/"])
        // SPEC-021: the read-only lsof pass for in-use detection (one per scan, REQ-TMP-03).
        XCTAssertEqual(AllowedCommand.listOpenFiles.executable, "/usr/sbin/lsof")
        XCTAssertEqual(AllowedCommand.listOpenFiles.arguments, ["-nPw", "-F", "pn"])
        XCTAssertEqual(AllowedCommand.allCases.count, 3, "nothing else can ever be run")
    }

    func testEveryAllowedCommandExistsOnThisMac() {
        for command in AllowedCommand.allCases {
            XCTAssertTrue(FileManager.default.isExecutableFile(atPath: command.executable), command.executable)
        }
    }

    func testVerifyingTheDiskRunsDiskutil() async throws {
        let runner = FakeRunner(.success(ProcessOutput(exitCode: 0, output: "Finished file system verification on disk3s1")))

        let outcome = try await maintenance(runner).run(.verifyDisk)

        XCTAssertEqual(runner.commands, [.verifyStartupDisk])
        XCTAssertEqual(outcome, .diskVerified(passed: true, log: "Finished file system verification on disk3s1"))
    }

    func testAFailedVerificationIsReportedNotThrown() async throws {
        let runner = FakeRunner(.success(ProcessOutput(exitCode: 1, output: "error: problems were found")))
        let outcome = try await maintenance(runner).run(.verifyDisk)
        XCTAssertEqual(outcome, .diskVerified(passed: false, log: "error: problems were found"))
    }

    func testListsTimeMachineSnapshots() async throws {
        let output = """
        Snapshots for disk /:
        com.apple.TimeMachine.2026-12-10-101010.local
        com.apple.TimeMachine.2026-12-11-090000.local

        """
        let runner = FakeRunner(.success(ProcessOutput(exitCode: 0, output: output)))

        let outcome = try await maintenance(runner).run(.listSnapshots)

        XCTAssertEqual(runner.commands, [.listLocalSnapshots])
        XCTAssertEqual(outcome, .snapshots([
            "com.apple.TimeMachine.2026-12-10-101010.local", "com.apple.TimeMachine.2026-12-11-090000.local"
        ]))
    }

    func testAFailingCommandThrowsWithItsExitCode() async {
        let runner = FakeRunner(.success(ProcessOutput(exitCode: 70, output: "no")))
        do {
            _ = try await maintenance(runner).run(.listSnapshots)
            XCTFail("expected a failure")
        } catch MaintenanceError.failed(let code, _) {
            XCTAssertEqual(code, 70)
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    func testAMissingExecutableThrows() async {
        let runner = FakeRunner(.failure(CocoaError(.fileNoSuchFile)))
        do {
            _ = try await maintenance(runner).run(.verifyDisk)
            XCTFail("expected a failure")
        } catch {}
    }

    func testPurgeableSpaceIsReadNotRun() async throws {
        let runner = FakeRunner(.success(ProcessOutput(exitCode: 0, output: "")))
        let outcome = try await maintenance(runner, purgeable: 5_000).run(.purgeableSpace)
        XCTAssertEqual(outcome, .purgeable(5_000))
        XCTAssertEqual(runner.commands, [])
    }

    func testAdministratorTasksAreNeverRunOnlyShown() async throws {
        let runner = FakeRunner(.success(ProcessOutput(exitCode: 0, output: "")))
        for task in MaintenanceTaskID.allCases where task.administratorCommand != nil {
            do {
                _ = try await maintenance(runner).run(task)
                XCTFail("\(task) must not run")
            } catch MaintenanceError.needsAdministrator {}
        }
        XCTAssertEqual(runner.commands, [])
    }
}
