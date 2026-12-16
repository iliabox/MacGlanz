// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzSystem
import XCTest

/// SPEC-008 REQ-PRF-01: the health check from raw readings (fakes), from raw readings (fakes).
final class HealthCheckerTests: XCTestCase {
    private struct FakeReadings: SystemReading {
        var version = "26.2"
        var disk: DiskCapacity? = DiskCapacity(total: 1_000, available: 250)
        var memory: RawMemory? = RawMemory(total: 16_384, pageSize: 16, appPages: 200, wiredPages: 100,
                                            compressedPages: 50, pressureLevel: 1)
        var battery: RawBattery?
        var smart: DiskSmartStatus?

        func osVersion() -> String { version }
        func diskCapacity() -> DiskCapacity? { disk }
        func memoryReading() -> RawMemory? { memory }
        func batteryReading() -> RawBattery? { battery }
        func smartReading() -> DiskSmartStatus? { smart }
    }

    func testCombinesTheReadings() {
        let status = HealthChecker(readings: FakeReadings()).status()

        XCTAssertEqual(status.osVersion, "26.2")
        XCTAssertEqual(status.disk?.available, 250)
        XCTAssertEqual(status.disk?.usedFraction ?? 0, 0.75, accuracy: 0.0001)
        XCTAssertEqual(status.memory, MemoryStatus(total: 16_384, used: 350 * 16, pressure: .normal))
        XCTAssertNil(status.battery, "a Mac without a battery shows none")
    }

    func testMemoryPressureLevels() {
        func pressure(_ level: Int32) -> MemoryPressure? {
            var readings = FakeReadings()
            readings.memory = RawMemory(total: 1, pageSize: 1, appPages: 0, wiredPages: 0, compressedPages: 0, pressureLevel: level)
            return HealthChecker(readings: readings).status().memory?.pressure
        }
        XCTAssertEqual([pressure(1), pressure(2), pressure(4), pressure(0)], [.normal, .warning, .critical, .normal])
    }

    func testAppleSiliconBatteryReportsPercentagesDirectly() {
        var readings = FakeReadings()
        readings.battery = RawBattery(currentCapacity: 80, maxCapacity: 100, designCapacity: 5_000,
                                      rawMaxCapacity: 4_500, cycleCount: 312, isCharging: true)
        let battery = HealthChecker(readings: readings).status().battery
        XCTAssertEqual(battery, BatteryStatus(chargePercent: 80, isCharging: true, cycleCount: 312, healthPercent: 90))
    }

    func testIntelBatteryReportsMilliampHours() {
        var readings = FakeReadings()
        readings.battery = RawBattery(currentCapacity: 3_000, maxCapacity: 4_000, designCapacity: 5_000,
                                      rawMaxCapacity: nil, cycleCount: nil, isCharging: false)
        let battery = HealthChecker(readings: readings).status().battery
        XCTAssertEqual(battery, BatteryStatus(chargePercent: 75, isCharging: false, cycleCount: nil, healthPercent: 80))
    }

    func testUnknownDesignCapacityGivesNoHealth() {
        var readings = FakeReadings()
        readings.battery = RawBattery(currentCapacity: 50, maxCapacity: 100, designCapacity: 0,
                                      rawMaxCapacity: nil, cycleCount: 3, isCharging: false)
        XCTAssertNil(HealthChecker(readings: readings).status().battery?.healthPercent)
    }

    func testSmartStatusPassesThroughAndIsNilWhenTheDiskReportsNone() {
        var readings = FakeReadings()
        XCTAssertNil(HealthChecker(readings: readings).status().smart)
        readings.smart = DiskSmartStatus(health: "Verified")
        XCTAssertEqual(HealthChecker(readings: readings).status().smart, DiskSmartStatus(health: "Verified"))
    }

}
