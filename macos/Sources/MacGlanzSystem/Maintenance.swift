// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Every command MacGlanz can run: fixed executable, fixed arguments, no shell (REQ-PRF-02).
public enum AllowedCommand: CaseIterable, Sendable, Equatable {
    case verifyStartupDisk
    case listLocalSnapshots
    /// SPEC-021 REQ-TMP-03: one read-only `lsof` pass for in-use detection.
    case listOpenFiles

    public var executable: String {
        switch self {
        case .verifyStartupDisk: "/usr/sbin/diskutil"
        case .listLocalSnapshots: "/usr/bin/tmutil"
        case .listOpenFiles: "/usr/sbin/lsof"
        }
    }

    public var arguments: [String] {
        switch self {
        case .verifyStartupDisk: ["verifyVolume", "/"]
        case .listLocalSnapshots: ["listlocalsnapshots", "/"]
        // -nP: no DNS lookup for every open connection (it took 16 s instead of 0.2); -w: no warnings.
        case .listOpenFiles: ["-nPw", "-F", "pn"]
        }
    }
}

public struct ProcessOutput: Sendable, Equatable {
    public let exitCode: Int32
    public let output: String

    public init(exitCode: Int32, output: String) {
        self.exitCode = exitCode
        self.output = output
    }
}

/// Runs a allowed command; nothing else can be passed in.
public protocol ProcessRunning: Sendable {
    func run(_ command: AllowedCommand) async throws -> ProcessOutput
}

public protocol PurgeableSpaceReading: Sendable {
    func purgeableBytes() -> Int64?
}

/// The maintenance tasks (SPEC-008, owner decision 1A): only what needs no administrator runs
/// here, one allowed command at a time; the rest throws `needsAdministrator`.
public struct Maintenance: MaintenanceRunning {
    private static let snapshotPrefix = "com.apple.TimeMachine."

    private let runner: any ProcessRunning
    private let space: any PurgeableSpaceReading

    public init(runner: any ProcessRunning, space: any PurgeableSpaceReading) {
        self.runner = runner
        self.space = space
    }

    public func run(_ task: MaintenanceTaskID) async throws -> MaintenanceOutcome {
        switch task {
        case .verifyDisk:
            let result = try await runner.run(.verifyStartupDisk)
            return .diskVerified(passed: result.exitCode == 0, log: result.output.trimmingCharacters(in: .whitespacesAndNewlines))
        case .listSnapshots:
            let result = try await runner.run(.listLocalSnapshots)
            guard result.exitCode == 0 else { throw MaintenanceError.failed(exitCode: result.exitCode, output: result.output) }
            let names = result.output.split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { $0.hasPrefix(Self.snapshotPrefix) }
            return .snapshots(names)
        case .purgeableSpace:
            return .purgeable(space.purgeableBytes() ?? 0)
        case .flushDNS, .rebuildSpotlight, .deleteSnapshots:
            throw MaintenanceError.needsAdministrator
        }
    }
}
