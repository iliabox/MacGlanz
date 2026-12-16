// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzSystem
import Synchronization
import XCTest

/// SPEC-021 REQ-TMP-03: one `lsof -F pn` pass per `inUsePaths()` call, parsed into a path set.
final class OpenFileCheckerTests: XCTestCase {
    /// A fake runner that records its commands and returns a programmed result. Fresh per test.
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

    private static let lsofFixture = """
        p100\ncom.apple.Safari\nn/private/tmp/session-a\np101\nMacGlanz\nn/private/var/folders/xx/cache.db\np100\nn/private/tmp/session-a\n
        """

    func testParsesTheLsofFpnOutputIntoAPathSet() {
        let paths = LsofOpenFileChecker.paths(fromLsofOutput: Self.lsofFixture)
        XCTAssertEqual(paths, ["/private/tmp/session-a", "/private/var/folders/xx/cache.db"])
    }

    func testEmptyOutputGivesAnEmptySet() {
        XCTAssertTrue(LsofOpenFileChecker.paths(fromLsofOutput: "").isEmpty)
    }

    func testInUsePathsSpawnsExactlyOneLsof() async throws {
        let runner = FakeRunner(.success(ProcessOutput(exitCode: 0, output: Self.lsofFixture)))

        let paths = try await LsofOpenFileChecker(runner: runner).inUsePaths()

        XCTAssertEqual(runner.commands, [.listOpenFiles], "exactly one lsof pass, never per-file")
        XCTAssertEqual(AllowedCommand.listOpenFiles.executable, "/usr/bin/lsof")
        XCTAssertEqual(AllowedCommand.listOpenFiles.arguments, ["-F", "pn"])
        XCTAssertEqual(paths.count, 2)
    }

    func testANonZeroExitThrowsSoTheScanCanFallBack() async {
        let runner = FakeRunner(.success(ProcessOutput(exitCode: 1, output: "lsof: error")))

        await XCTAssertThrowsAsyncError(try await LsofOpenFileChecker(runner: runner).inUsePaths()) { error in
            XCTAssertEqual(error as? OpenFileError, .lsofFailed(exitCode: 1, output: "lsof: error"))
        }
    }
}

/// Helper: assert an async throwing call throws (XCTAssertThrowsError has no async twin here).
private func XCTAssertThrowsAsyncError<T>(
    _ expression: @autoclosure () async throws -> T,
    _ message: String = "",
    file: StaticString = #filePath,
    line: UInt = #line,
    _ errorHandler: (any Error) -> Void = { _ in }
) async {
    do {
        _ = try await expression()
        XCTFail(message, file: file, line: line)
    } catch {
        errorHandler(error)
    }
}
