// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// The real launchd activation (SPEC-013 REQ-AUT-02): fixed `launchctl` invocations via `Process`,
/// never a shell string. Per-user jobs only — no root, no system domain.
public struct LaunchctlController: LaunchdControlling {
    public init() {}

    public func load(jobAt url: URL, label: String) throws {
        try Self.requireZero(Self.run("/bin/launchctl", ["load", "-w", url.path(percentEncoded: false)]),
                            "launchctl load \(label)")
    }

    public func unload(jobAt url: URL, label: String) throws {
        try Self.requireZero(Self.run("/bin/launchctl", ["unload", "-w", url.path(percentEncoded: false)]),
                            "launchctl unload \(label)")
    }

    public func isLoaded(label: String) -> Bool {
        Self.run("/bin/launchctl", ["list", label]) == 0
    }

    private static func requireZero(_ exitCode: Int32, _ what: String) throws {
        guard exitCode == 0 else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "\(what) failed with exit code \(exitCode)"])
        }
    }

    private static func run(_ executable: String, _ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        guard (try? process.run()) != nil else { return -1 }
        process.waitUntilExit()
        return process.terminationStatus
    }
}
