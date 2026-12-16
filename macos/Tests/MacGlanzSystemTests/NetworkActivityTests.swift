// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Darwin
import Foundation
import MacGlanzCore
@testable import MacGlanzSystem
import TestingUtilities
import XCTest

/// SPEC-010 REQ-MBA-02: network throughput between two looks (clock injected), and the
/// `NET_RT_IFLIST2` walk is tested on a synthetic buffer, never on the real sysctl.
final class NetworkActivityTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    func testTheFirstLookShowsNoRateYetAndTheSecondOneDoes() {
        let reading = StubNetworkActivity(totals: [1_000, 3_000])
        let clock = MockClock(base)
        let sut = NetworkThroughput(reading: reading, clock: clock)

        XCTAssertNil(sut.bytesPerSecond(), "nil until there are two looks")

        clock.advance(by: 2)
        XCTAssertEqual(sut.bytesPerSecond(), 1000, "2000 bytes over 2 seconds")
    }

    func testAResetCounterGivesNoRate() {
        let reading = StubNetworkActivity(totals: [5_000, 10])
        let sut = NetworkThroughput(reading: reading, clock: MockClock(base))

        XCTAssertNil(sut.bytesPerSecond())
        XCTAssertNil(sut.bytesPerSecond(), "the counter went backwards (interface reset)")
    }

    func testNoReadingGivesNoRate() {
        let sut = NetworkThroughput(reading: StubNetworkActivity(), clock: MockClock(base))
        XCTAssertNil(sut.bytesPerSecond())
    }

    func testTheIflist2WalkSumsTheInterfaceCounters() {
        var first = if_msghdr2()
        first.ifm_msglen = UInt16(MemoryLayout<if_msghdr2>.stride)
        first.ifm_data.ifi_ibytes = 1_000
        first.ifm_data.ifi_obytes = 500
        var second = if_msghdr2()
        second.ifm_msglen = UInt16(MemoryLayout<if_msghdr2>.stride)
        second.ifm_data.ifi_ibytes = 2_000
        second.ifm_data.ifi_obytes = 1_500
        let buffer = Data(bytes: &first, count: MemoryLayout<if_msghdr2>.stride)
            + Data(bytes: &second, count: MemoryLayout<if_msghdr2>.stride)

        let parsed = SystemNetworkBytes.parse(buffer)
        XCTAssertEqual(parsed?.received, 3_000)
        XCTAssertEqual(parsed?.sent, 2_000)
    }

    func testTheIflist2WalkStopsAtATruncatedMessageAndEmptyGivesNil() {
        var message = if_msghdr2()
        message.ifm_msglen = UInt16(MemoryLayout<if_msghdr2>.stride)
        message.ifm_data.ifi_ibytes = 7
        let truncated = Data(bytes: &message, count: MemoryLayout<if_msghdr2>.stride - 4)

        XCTAssertNil(SystemNetworkBytes.parse(Data()))
        XCTAssertNil(SystemNetworkBytes.parse(truncated), "a truncated buffer yields no reading")
    }
}
