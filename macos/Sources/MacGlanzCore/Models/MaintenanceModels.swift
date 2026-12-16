// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// The closed set of maintenance tasks (SPEC-008 REQ-PRF-02).
public enum MaintenanceTaskID: String, CaseIterable, Sendable, Identifiable {
    case verifyDisk = "verify-disk"
    case listSnapshots = "tm-list-snapshots"
    case purgeableSpace = "purgeable-space"
    case flushDNS = "flush-dns"
    case rebuildSpotlight = "rebuild-spotlight"
    case deleteSnapshots = "tm-delete-snapshots"

    public var id: String { rawValue }

    /// The exact Terminal command for a task that needs an administrator (owner decision 1A:
    /// MacGlanz never gets root; the person copies and runs it). Nil for tasks MacGlanz runs.
    public var administratorCommand: String? {
        switch self {
        case .verifyDisk, .listSnapshots, .purgeableSpace: nil
        case .flushDNS: "sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder"
        case .rebuildSpotlight: "sudo mdutil -E /"
        case .deleteSnapshots: "sudo tmutil deletelocalsnapshots /"
        }
    }

    public var runsInMacGlanz: Bool { administratorCommand == nil }
}

/// What a task found.
public enum MaintenanceOutcome: Sendable, Equatable {
    case diskVerified(passed: Bool, log: String)
    case snapshots([String])
    case purgeable(Int64)
}

public enum MaintenanceError: Error, Sendable, Equatable {
    /// MacGlanz never gets root; the person runs `administratorCommand` themselves.
    case needsAdministrator
    case failed(exitCode: Int32, output: String)
}

public protocol MaintenanceRunning: Sendable {
    func run(_ task: MaintenanceTaskID) async throws -> MaintenanceOutcome
}

/// Puts text on the clipboard, for commands the person runs themselves.
public protocol ClipboardWriting: Sendable {
    func copy(_ text: String)
}
