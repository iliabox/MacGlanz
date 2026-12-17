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
        XCTAssertEqual(paths.count, 2)
    }

    func testEscapedNamesAreDecoded() {
        let output = #"""
            n/tmp/\xd0\xb7\xd0\xb2\xd1\x96\xd1\x82.txt
            n/tmp/звіт 2.txt
            n/tmp/back\\slash \\x41.txt
            n/tmp/two\nlines
            n/tmp/odd\q \xzz
            n/tmp/cut\
            n/tmp/not-utf8\xff
            """#
        XCTAssertEqual(LsofOpenFileChecker.paths(fromLsofOutput: output), [
            "/tmp/звіт.txt", "/tmp/звіт 2.txt", #"/tmp/back\slash \x41.txt"#, "/tmp/two\nlines",
            #"/tmp/odd\q \xzz"#, #"/tmp/cut\"#, #"/tmp/not-utf8\xff"#
        ])
    }

    func testAnEmptyListIsAFailedCheckNotNothingOpen() async {
        let runner = FakeRunner(.success(ProcessOutput(exitCode: 0, output: "")))

        await XCTAssertThrowsAsyncError(try await LsofOpenFileChecker(runner: runner).inUsePaths()) { error in
            XCTAssertEqual(error as? OpenFileError, .lsofFailed(exitCode: 0, output: ""))
        }
    }

    /// The real lsof on this Mac: the fakes above cannot notice a wrong path or wrong arguments.
    func testTheRealLsofFindsAFileThisProcessHasOpen() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "відкритий \(UUID().uuidString).txt")
        try Data("open".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }

        let paths = try await LsofOpenFileChecker(runner: FoundationProcessRunner()).inUsePaths()

        let name = file.lastPathComponent
        XCTAssertTrue(paths.contains { $0.hasSuffix("/" + name) }, "\(paths.count) open files, none is ours")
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
