// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import MacGlanzSystem
import Synchronization
import XCTest

/// SPEC-010 REQ-MBA-02: how busy all cores together were between two looks.
final class CPULoadTests: XCTestCase {
    private final class FakeTicks: CPUTickSampling {
        private let samples: Mutex<[CPUTicks]>

        init(_ samples: [CPUTicks]) {
            self.samples = Mutex(samples)
        }

        func ticks() -> CPUTicks? {
            samples.withLock { $0.isEmpty ? nil : $0.removeFirst() }
        }
    }

    func testTheShareOfBusyTicksBetweenTwoLooks() {
        let load = CPULoad(sampler: FakeTicks([
            CPUTicks(busy: 100, idle: 900), CPUTicks(busy: 400, idle: 1_600)
        ]))

        XCTAssertNil(load.cpuPercent(), "one look is not enough")
        XCTAssertEqual(load.cpuPercent() ?? -1, 30, accuracy: 0.001)
    }

    func testNoTimePassedGivesNothing() {
        let load = CPULoad(sampler: FakeTicks([CPUTicks(busy: 1, idle: 1), CPUTicks(busy: 1, idle: 1)]))
        _ = load.cpuPercent()
        XCTAssertNil(load.cpuPercent())
    }

    func testACounterResetGivesNothing() {
        let load = CPULoad(sampler: FakeTicks([CPUTicks(busy: 500, idle: 100), CPUTicks(busy: 100, idle: 200)]))

        _ = load.cpuPercent()

        XCTAssertNil(load.cpuPercent(), "a counter that went down cannot be compared")
    }

    func testTheKernelTickCountersAreReadable() throws {
        let ticks = try XCTUnwrap(HostCPUTicks().ticks())

        XCTAssertGreaterThan(ticks.busy + ticks.idle, 0)
    }
}
