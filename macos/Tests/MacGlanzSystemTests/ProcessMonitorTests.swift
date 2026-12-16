// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzSystem
import Synchronization
import XCTest

/// SPEC-008 REQ-PRF-04: the heaviest processes by processor and by memory, from two samples.
/// Only the person's own regular apps can be quit (owner decision 2A). Read only here.
final class ProcessMonitorTests: XCTestCase {
    private final class FakeSampler: ProcessSampling {
        private let samples: Mutex<[[ProcessSample]]>

        init(_ samples: [[ProcessSample]]) {
            self.samples = Mutex(samples)
        }

        func sample() -> [ProcessSample] {
            samples.withLock { $0.count > 1 ? $0.removeFirst() : $0.first ?? [] }
        }
    }

    private struct FakeApps: RegularAppListing {
        let apps: [Int32: String]
        func regularApps() -> [Int32: String] { apps }
    }

    private final class FakeClock: Sendable {
        private let times = Mutex<[UInt64]>([])

        init(_ times: [UInt64]) {
            self.times.withLock { $0 = times }
        }

        func now() -> UInt64 {
            times.withLock { $0.count > 1 ? $0.removeFirst() : $0.first ?? 0 }
        }
    }

    private static let second: UInt64 = 1_000_000_000

    private func monitor(_ samples: [[ProcessSample]], apps: [Int32: String] = [:]) -> ProcessMonitor {
        let clock = FakeClock([0, 2 * Self.second])
        return ProcessMonitor(sampler: FakeSampler(samples), apps: FakeApps(apps: apps), clock: clock.now)
    }

    func testCPUIsTheShareOfTimeBetweenTwoSamples() {
        let first = [ProcessSample(pid: 10, name: "editor", cpuTime: 0, memory: 500),
                     ProcessSample(pid: 20, name: "indexer", cpuTime: 0, memory: 900)]
        let second = [ProcessSample(pid: 10, name: "editor", cpuTime: Self.second, memory: 600),
                      ProcessSample(pid: 20, name: "indexer", cpuTime: 3 * Self.second, memory: 900)]
        let monitor = monitor([first, second], apps: [10: "Editor"])

        _ = monitor.snapshot()
        let snapshot = monitor.snapshot()

        XCTAssertEqual(snapshot.map(\.pid), [20, 10], "busiest first")
        XCTAssertEqual(snapshot[0].cpuPercent, 150, accuracy: 0.01, "more than one core counts above 100%")
        XCTAssertEqual(snapshot[1].cpuPercent, 50, accuracy: 0.01)
        XCTAssertEqual(snapshot[1].memory, 600)
    }

    func testRegularAppsHaveTheirAppNameAndCanBeQuit() {
        let samples = [[ProcessSample(pid: 10, name: "editor", cpuTime: 0, memory: 1),
                        ProcessSample(pid: 30, name: "launchd", cpuTime: 0, memory: 1)]]
        let snapshot = monitor(samples, apps: [10: "Editor"]).snapshot()

        let editor = snapshot.first { $0.pid == 10 }
        let daemon = snapshot.first { $0.pid == 30 }
        XCTAssertEqual(editor?.name, "Editor")
        XCTAssertEqual(editor?.canQuit, true)
        XCTAssertEqual(daemon?.name, "launchd")
        XCTAssertEqual(daemon?.canQuit, false, "background and system processes are never quit")
    }

    func testTheFirstSampleShowsNoCPUYet() {
        let snapshot = monitor([[ProcessSample(pid: 10, name: "editor", cpuTime: 5 * Self.second, memory: 1)]]).snapshot()
        XCTAssertEqual(snapshot.first?.cpuPercent, 0)
    }

}
