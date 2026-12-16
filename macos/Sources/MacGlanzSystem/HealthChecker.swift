// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Raw VM figures from the kernel.
public struct RawMemory: Sendable, Equatable {
    public let total: Int64
    public let pageSize: Int64
    public let appPages: Int64
    public let wiredPages: Int64
    public let compressedPages: Int64
    /// `kern.memorystatus_vm_pressure_level`: 1 normal, 2 warning, 4 critical.
    public let pressureLevel: Int32

    public init(total: Int64, pageSize: Int64, appPages: Int64, wiredPages: Int64, compressedPages: Int64, pressureLevel: Int32) {
        self.total = total
        self.pageSize = pageSize
        self.appPages = appPages
        self.wiredPages = wiredPages
        self.compressedPages = compressedPages
        self.pressureLevel = pressureLevel
    }
}

/// Raw figures from the AppleSmartBattery IOKit service.
public struct RawBattery: Sendable, Equatable {
    public let currentCapacity: Int
    public let maxCapacity: Int
    public let designCapacity: Int
    public let rawMaxCapacity: Int?
    public let cycleCount: Int?
    public let isCharging: Bool

    public init(currentCapacity: Int, maxCapacity: Int, designCapacity: Int, rawMaxCapacity: Int?, cycleCount: Int?, isCharging: Bool) {
        self.currentCapacity = currentCapacity
        self.maxCapacity = maxCapacity
        self.designCapacity = designCapacity
        self.rawMaxCapacity = rawMaxCapacity
        self.cycleCount = cycleCount
        self.isCharging = isCharging
    }
}

/// Where the readings come from, so the arithmetic can be tested with fixed numbers.
public protocol SystemReading: Sendable {
    func osVersion() -> String
    func diskCapacity() -> DiskCapacity?
    func memoryReading() -> RawMemory?
    func batteryReading() -> RawBattery?
    /// SMART-relevant disk info where the disk reports it; nil when unavailable (REQ-PRF-01).
    func smartReading() -> DiskSmartStatus?
}

public extension SystemReading {
    func smartReading() -> DiskSmartStatus? { nil }
}

/// The health check (SPEC-008 REQ-PRF-01): real readings only (CON-07). Read only.
public struct HealthChecker: HealthChecking {
    private let readings: any SystemReading

    public init(readings: any SystemReading) {
        self.readings = readings
    }

    public func status() -> HealthStatus {
        HealthStatus(
            osVersion: readings.osVersion(), disk: readings.diskCapacity(),
            memory: readings.memoryReading().map(Self.memory), battery: readings.batteryReading().map(Self.battery),
            smart: readings.smartReading()
        )
    }

    static func memory(_ raw: RawMemory) -> MemoryStatus {
        let pressure: MemoryPressure = switch raw.pressureLevel {
        case 4: .critical
        case 2: .warning
        default: .normal
        }
        let used = (raw.appPages + raw.wiredPages + raw.compressedPages) * raw.pageSize
        return MemoryStatus(total: raw.total, used: used, pressure: pressure)
    }

    /// Apple silicon reports the charge and the full charge in percent and the real full charge
    /// in `AppleRawMaxCapacity` (mAh); older Macs report everything in mAh.
    static func battery(_ raw: RawBattery) -> BatteryStatus {
        let inPercent = raw.maxCapacity <= 100
        let charge = inPercent ? raw.currentCapacity : percent(raw.currentCapacity, of: raw.maxCapacity) ?? 0
        let fullCharge = raw.rawMaxCapacity ?? (inPercent ? nil : raw.maxCapacity)
        let health = fullCharge.flatMap { percent($0, of: raw.designCapacity) }
        return BatteryStatus(
            chargePercent: min(100, max(0, charge)), isCharging: raw.isCharging, cycleCount: raw.cycleCount, healthPercent: health
        )
    }

    private static func percent(_ part: Int, of whole: Int) -> Int? {
        guard whole > 0 else { return nil }
        return Int((Double(part) * 100 / Double(whole)).rounded())
    }
}
