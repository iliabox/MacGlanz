// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Evicts one item's local copy through the OS's own mechanism: `/usr/bin/brctl evict <path>`
/// (SPEC-018 REQ-CLD-04/05) — the Finder "Remove Download" equivalent. Fixed executable, one
/// argument, no shell; MacGlanz never moves or deletes anything inside a cloud folder itself.
/// The runner is injectable so tests never start a real process.
public final class BrctlEvictor: CloudEvicting {
    private let run: @Sendable (String, [String]) throws -> Int32

    public init(run: (@Sendable (String, [String]) throws -> Int32)? = nil) {
        self.run = run ?? Self.brctl
    }

    public func evict(_ url: URL) throws {
        let code = try run("/usr/bin/brctl", ["evict", url.path])
        guard code == 0 else {
            throw MacGlanzError.evictFailed(url, underlying: "brctl exited \(code)")
        }
    }

    /// The real `brctl` run; the only place a process is started here.
    private static func brctl(_ executable: String, _ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }
}
