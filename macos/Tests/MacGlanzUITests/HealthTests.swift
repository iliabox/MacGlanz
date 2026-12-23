// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-008 REQ-PRF-01 through the UI model: real readings, refreshed on request.
@MainActor
final class HealthTests: XCTestCase {
    private static let status = HealthStatus(
        osVersion: "26.2", disk: DiskCapacity(total: 1_000, available: 100),
        memory: MemoryStatus(total: 16, used: 12, pressure: .warning),
        battery: BatteryStatus(chargePercent: 80, isCharging: false, cycleCount: 300, healthPercent: 79)
    )

    func testNothingIsReadUntilTheScreenAsks() async throws {
        let fixture = JunkFixture(health: StubHealth(Self.status))
        let model = try fixture.makeModel()
        XCTAssertNil(model.performance.health)

        await model.performance.refreshHealth()

        XCTAssertEqual(model.performance.health, Self.status)
        XCTAssertEqual(fixture.health.calls, 1)
    }

    func testAdviceFollowsTheReadings() async throws {
        let model = try JunkFixture(health: StubHealth(Self.status)).makeModel()
        await model.performance.refreshHealth()

        XCTAssertEqual(model.performance.healthAdvice, [.lowDiskSpace, .memoryPressure, .batteryService])
    }

    func testAHealthyMacNeedsNoAdvice() async throws {
        let healthy = HealthStatus(
            osVersion: "26.2", disk: DiskCapacity(total: 1_000, available: 500),
            memory: MemoryStatus(total: 16, used: 8, pressure: .normal), battery: nil
        )
        let model = try JunkFixture(health: StubHealth(healthy)).makeModel()
        await model.performance.refreshHealth()
        XCTAssertEqual(model.performance.healthAdvice, [])
    }
}
