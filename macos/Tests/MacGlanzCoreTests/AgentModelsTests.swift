// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// SPEC-010 REQ-MBA-02/04: the agent status crosses XPC as JSON, network metric included.
final class AgentModelsTests: XCTestCase {
    func testAgentStatusRoundTripsThroughJSONWithTheNetworkMetric() throws {
        let status = AgentStatus(
            cpuPercent: 12.5, ramUsedBytes: 8_000_000_000, freeDiskBytes: 100_000_000_000,
            batteryPercent: 80, trashBytes: 3_000_000, networkBytesPerSecond: 42_000, appRunning: true
        )

        let data = try JSONEncoder().encode(status)
        let decoded = try JSONDecoder().decode(AgentStatus.self, from: data)

        XCTAssertEqual(decoded, status)
        XCTAssertEqual(decoded.networkBytesPerSecond, 42_000)
        XCTAssertEqual(decoded.appRunning, true)
    }

    func testAgentStatusWithEverythingNilExceptTheRequired() throws {
        let status = AgentStatus(
            cpuPercent: nil, ramUsedBytes: 0, freeDiskBytes: 0,
            batteryPercent: nil, trashBytes: 0, networkBytesPerSecond: nil, appRunning: false
        )
        let decoded = try JSONDecoder().decode(AgentStatus.self, from: try JSONEncoder().encode(status))
        XCTAssertEqual(decoded, status)
        XCTAssertNil(decoded.cpuPercent)
        XCTAssertNil(decoded.networkBytesPerSecond)
    }
}
