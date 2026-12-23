// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// The arguments still to read, in order.
struct Arguments {
    private var remaining: ArraySlice<String>
    private let command: String
    private let currentDirectory: URL
    private let homeDirectory: URL

    init(_ arguments: [String], command: String, currentDirectory: URL, homeDirectory: URL) {
        self.remaining = arguments[...]
        self.command = command
        self.currentDirectory = currentDirectory
        self.homeDirectory = homeDirectory
    }

    /// The next `--option`; anything else left over is an error.
    mutating func nextOption() throws(UsageError) -> String? {
        guard let next = remaining.popFirst() else { return nil }
        guard next.hasPrefix("-") else { throw UsageError("Unexpected argument '\(next)'.") }
        return next
    }

    mutating func nextPositional() -> String? {
        guard let next = remaining.first, !next.hasPrefix("-") else { return nil }
        return remaining.popFirst()
    }

    mutating func value(for option: String) throws(UsageError) -> String {
        guard let value = remaining.popFirst() else { throw UsageError("Option '\(option)' needs a value.") }
        return value
    }

    /// Reads the rest as on/off flags from `allowed`.
    mutating func flags(allowed: Set<String>) throws(UsageError) -> Set<String> {
        var found: Set<String> = []
        while let option = try nextOption() {
            guard allowed.contains(option) else { throw unknown(option) }
            found.insert(option)
        }
        return found
    }

    /// The value of `--min-size`.
    func byteCount(_ text: String) throws(UsageError) -> Int64 {
        guard let value = Int64(text), value >= 0 else {
            throw UsageError("'--min-size' must be a whole number of bytes, not '\(text)'.")
        }
        return value
    }

    func unknown(_ option: String) -> UsageError {
        UsageError("Unknown option '\(option)' for '\(command)'.")
    }

    /// Relative paths start from the current folder, `~` from the home folder, like a shell.
    func url(_ text: String, isDirectory: Bool) -> URL {
        let hint: URL.DirectoryHint = isDirectory ? .isDirectory : .notDirectory
        if text == "~" || text.hasPrefix("~/") {
            return text == "~" ? homeDirectory : homeDirectory.appending(path: String(text.dropFirst(2)), directoryHint: hint)
        }
        return URL(filePath: text, directoryHint: hint, relativeTo: currentDirectory).absoluteURL
    }
}
