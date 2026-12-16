// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// The health models' computed properties (SPEC-008).
final class HealthModelsTests: XCTestCase {
    func testARunningProcessIsIdentifiedByItsPID() {
        let process = RunningProcess(pid: 42, name: "Zed", cpuPercent: 12.5, memory: 1_000, canQuit: true)
        XCTAssertEqual(process.id, 42)
    }

    func testUsedFractionIsClampedBetweenZeroAndOne() {
        XCTAssertEqual(DiskCapacity(total: 1000, available: 250).usedFraction, 0.75)
        XCTAssertEqual(DiskCapacity(total: 0, available: 0).usedFraction, 0, "no disk, no crash, no division by zero")
        XCTAssertEqual(DiskCapacity(total: 1000, available: 2000).usedFraction, 0, "more available than total clamps to zero")
        XCTAssertEqual(DiskCapacity(total: 1000, available: -5).usedFraction, 1, "negative available clamps to one")
    }
}
