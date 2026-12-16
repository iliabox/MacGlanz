// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Space on the startup disk (SPEC-008 REQ-PRF-01).
public struct DiskCapacity: Sendable, Equatable {
    public let total: Int64
    /// What macOS can make available, purgeable space included.
    public let available: Int64

    public init(total: Int64, available: Int64) {
        self.total = total
        self.available = available
    }

    public var usedFraction: Double {
        guard total > 0 else { return 0 }
        return min(1, max(0, Double(total - available) / Double(total)))
    }
}

/// How hard macOS works to find memory, as the kernel reports it.
public enum MemoryPressure: Sendable, Equatable {
    case normal
    case warning
    case critical
}

public struct MemoryStatus: Sendable, Equatable {
    public let total: Int64
    /// App memory, wired and compressed, as Activity Monitor counts "Memory Used".
    public let used: Int64
    public let pressure: MemoryPressure

    public init(total: Int64, used: Int64, pressure: MemoryPressure) {
        self.total = total
        self.used = used
        self.pressure = pressure
    }
}

public struct BatteryStatus: Sendable, Equatable {
    public let chargePercent: Int
    public let isCharging: Bool
    public let cycleCount: Int?
    /// Full charge now against the design capacity; nil when unknown.
    public let healthPercent: Int?

    public init(chargePercent: Int, isCharging: Bool, cycleCount: Int?, healthPercent: Int?) {
        self.chargePercent = chargePercent
        self.isCharging = isCharging
        self.cycleCount = cycleCount
        self.healthPercent = healthPercent
    }
}

/// SMART-relevant disk info where the disk reports it (REQ-PRF-01); nil when the disk or driver
/// reports none (e.g. most NVMe SSDs expose no SATA-style SMART block).
public struct DiskSmartStatus: Sendable, Equatable {
    /// The disk's own overall-health verdict, e.g. "Verified" or "Failing".
    public let health: String

    public init(health: String) {
        self.health = health
    }
}

/// Real readings only (CON-07); nil where the Mac has no such part or it cannot be read.
public struct HealthStatus: Sendable, Equatable {
    public let osVersion: String
    public let disk: DiskCapacity?
    public let memory: MemoryStatus?
    public let battery: BatteryStatus?
    public let smart: DiskSmartStatus?

    public init(
        osVersion: String, disk: DiskCapacity?, memory: MemoryStatus?, battery: BatteryStatus?,
        smart: DiskSmartStatus? = nil
    ) {
        self.osVersion = osVersion
        self.disk = disk
        self.memory = memory
        self.battery = battery
        self.smart = smart
    }
}

public protocol HealthChecking: Sendable {
    func status() -> HealthStatus
}

/// One running process (SPEC-008 REQ-PRF-04).
public struct RunningProcess: Identifiable, Sendable, Equatable {
    public let pid: Int32
    public let name: String
    /// Share of one core since the last look; above 100 when it uses several.
    public let cpuPercent: Double
    /// Memory as Activity Monitor shows it (physical footprint).
    public let memory: Int64
    /// Only the person's own regular apps (owner decision 2A).
    public let canQuit: Bool

    public init(pid: Int32, name: String, cpuPercent: Double, memory: Int64, canQuit: Bool) {
        self.pid = pid
        self.name = name
        self.cpuPercent = cpuPercent
        self.memory = memory
        self.canQuit = canQuit
    }

    public var id: Int32 { pid }
}

public protocol ProcessListing: Sendable {
    /// The processes now, busiest first.
    func snapshot() -> [RunningProcess]
}

/// Asks a regular app to quit the normal way, like ⌘Q; never forces (owner decision 2A).
public protocol AppQuitting: Sendable {
    func quit(processID: Int32)
}

/// How busy all processor cores together were since the last look, in percent (SPEC-010).
public protocol CPULoadReading: Sendable {
    /// Nil until there are two looks to compare.
    func cpuPercent() -> Double?
}

/// Whether a scheduled run should wait (SPEC-013 REQ-AUT-05, owner decision 4A).
public protocol PowerStateReading: Sendable {
    /// On battery, or Low Power Mode is on.
    var shouldSaveEnergy: Bool { get }
}

/// One quiet local notification (SPEC-013 REQ-AUT-07, owner decision 5A).
public protocol RunNotifying: Sendable {
    func notify(title: String, body: String)
}
