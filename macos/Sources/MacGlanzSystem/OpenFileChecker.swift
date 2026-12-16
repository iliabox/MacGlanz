// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Why the one `lsof` pass failed (SPEC-021 §6: the scan falls back to the recency rule).
public enum OpenFileError: Error, Equatable, Sendable {
    case lsofFailed(exitCode: Int32, output: String)
}

/// The real in-use check (SPEC-021 REQ-TMP-03): ONE `lsof -F pn` pass per call, parsed into a set
/// of absolute paths. Read-only, unprivileged, fixed executable + fixed arguments (REQ-PRF-02).
public struct LsofOpenFileChecker: OpenFileChecking {
    private let runner: any ProcessRunning

    public init(runner: any ProcessRunning) {
        self.runner = runner
    }

    public func inUsePaths() async throws -> Set<String> {
        let result = try await runner.run(.listOpenFiles)
        guard result.exitCode == 0 else {
            throw OpenFileError.lsofFailed(exitCode: result.exitCode, output: result.output)
        }
        return Self.paths(fromLsofOutput: result.output)
    }

    /// `lsof -F pn` prints one field per line (`p<pid>`, `n<path>`); the `n` lines are the paths.
    /// Split out so tests cover the parsing without spawning lsof.
    public static func paths(fromLsofOutput output: String) -> Set<String> {
        var paths: Set<String> = []
        for line in output.split(whereSeparator: \.isNewline) where line.hasPrefix("n") {
            let path = String(line.dropFirst())
            if !path.isEmpty { paths.insert(path) }
        }
        return paths
    }
}
