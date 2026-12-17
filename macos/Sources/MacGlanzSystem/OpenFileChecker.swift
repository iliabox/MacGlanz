// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Why the one `lsof` pass failed (SPEC-021 §6: the scan falls back to the recency rule).
public enum OpenFileError: Error, Equatable, Sendable {
    case lsofFailed(exitCode: Int32, output: String)
}

/// The real in-use check (SPEC-021 REQ-TMP-03): ONE `lsof -nPw -F pn` pass per call, parsed into a set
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
        let paths = Self.paths(fromLsofOutput: result.output)
        // Some file is always open (lsof itself is one), so an empty list is a failed check.
        guard !paths.isEmpty else { throw OpenFileError.lsofFailed(exitCode: 0, output: result.output) }
        return paths
    }

    /// `lsof -F pn` prints one field per line (`p<pid>`, `n<path>`); the `n` lines are the paths.
    /// Split out so tests cover the parsing without spawning lsof.
    public static func paths(fromLsofOutput output: String) -> Set<String> {
        var paths: Set<String> = []
        for line in output.split(whereSeparator: \.isNewline) where line.hasPrefix("n") {
            let path = unescaped(line.dropFirst())
            if !path.isEmpty { paths.insert(path) }
        }
        return paths
    }

    /// lsof escapes a backslash and, outside a UTF-8 locale (an app started from the Finder has
    /// none), every byte of a non-ASCII name: `é` is printed as `\xc3\xa9`.
    private static func unescaped(_ name: Substring) -> String {
        guard name.contains("\\") else { return String(name) }
        let simple: [UInt8: UInt8] = [
            UInt8(ascii: "n"): 0x0A, UInt8(ascii: "t"): 0x09, UInt8(ascii: "r"): 0x0D,
            UInt8(ascii: "b"): 0x08, UInt8(ascii: "f"): 0x0C, UInt8(ascii: "\\"): UInt8(ascii: "\\")
        ]
        var bytes: [UInt8] = []
        var rest = name.utf8
        while let byte = rest.popFirst() {
            guard byte == UInt8(ascii: "\\"), let code = rest.first else {
                bytes.append(byte)
                continue
            }
            if let plain = simple[code] {
                bytes.append(plain)
                rest.removeFirst()
            } else if code == UInt8(ascii: "x"), let hex = String(rest.dropFirst().prefix(2)), let value = UInt8(hex, radix: 16) {
                bytes.append(value)
                rest.removeFirst(3)
            } else {
                bytes.append(byte)
            }
        }
        return String(bytes: bytes, encoding: .utf8) ?? String(name)
    }
}
