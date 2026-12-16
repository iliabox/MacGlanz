// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import Synchronization
import TestingUtilities
import XCTest

/// SPEC-003: Smart Scan runs every module with a worker limit, streams one progress value,
/// can be cancelled, and merges the reports into one.
final class ScanEngineTests: XCTestCase {
    private func item(_ path: String, _ size: Int64, _ category: ScanCategory = .systemJunk) -> ScanItem {
        ScanItem(path: URL(filePath: path), size: size, category: category)
    }

    private func report(_ module: String, _ items: [ScanItem], at seconds: TimeInterval, warnings: [String] = []) -> ScanReport {
        ScanReport(
            module: module, items: items, startedAt: Date(timeIntervalSince1970: seconds),
            finishedAt: Date(timeIntervalSince1970: seconds + 10), warnings: warnings
        )
    }

    func testMergeDeduplicatesByPathAndCategory() {
        let first = report("junk", [item("/a", 10), item("/b", 30)], at: 100)
        let second = report("large", [item("/a", 10), item("/a", 10, .largeOldFiles)], at: 105)

        let merged = ScanEngine.merge([first, second])

        XCTAssertEqual(merged.module, "smart-scan")
        XCTAssertEqual(merged.items.map(\.path.lastPathComponent), ["b", "a", "a"], "largest first, ties keep module order")
        XCTAssertEqual(merged.items.map(\.category), [.systemJunk, .systemJunk, .largeOldFiles])
        XCTAssertEqual(merged.totalBytes, 50, "the same path in the same category counts once")
    }

    func testMergeKeepsEveryWarningAndTheWholeTimeSpan() {
        let merged = ScanEngine.merge([
            report("junk", [], at: 100, warnings: ["one"]),
            report("large", [], at: 90, warnings: ["two"])
        ])

        XCTAssertEqual(merged.warnings, ["one", "two"])
        XCTAssertEqual(merged.startedAt, Date(timeIntervalSince1970: 90))
        XCTAssertEqual(merged.finishedAt, Date(timeIntervalSince1970: 110))
    }

    func testMergeOfNoReportsFallsBackToTheClock() {
        let clock = MockClock(Date(timeIntervalSince1970: 5_000))

        let merged = ScanEngine.merge([], clock: clock)

        XCTAssertEqual(merged.module, "smart-scan")
        XCTAssertTrue(merged.items.isEmpty)
        XCTAssertEqual(merged.startedAt, Date(timeIntervalSince1970: 5_000))
        XCTAssertEqual(merged.finishedAt, Date(timeIntervalSince1970: 5_000))
    }

    func testMergeWithAClockStillUsesTheReportsTimeSpan() {
        let clock = MockClock(Date(timeIntervalSince1970: 5_000))

        let merged = ScanEngine.merge([report("junk", [item("/a", 10)], at: 100)], clock: clock)

        XCTAssertEqual(merged.startedAt, Date(timeIntervalSince1970: 100))
        XCTAssertEqual(merged.finishedAt, Date(timeIntervalSince1970: 110))
    }

    func testRunsEveryScannerAndMergesTheirReports() async {
        let engine = ScanEngine(scanners: [
            StubScanner(items: [item("/a", 10)]),
            StubScanner(items: [item("/b", 20, .largeOldFiles)])
        ], workerLimit: 4)

        let merged = await engine.scan(ScanContext())

        XCTAssertEqual(Set(merged.items.map(\.path.lastPathComponent)), ["a", "b"])
        XCTAssertEqual(merged.totalBytes, 30)
    }

    func testNeverRunsMoreScannersAtOnceThanTheWorkerLimit() async {
        let probe = ConcurrencyProbe()
        let engine = ScanEngine(scanners: (0..<6).map { _ in ProbeScanner(probe: probe) }, workerLimit: 2)

        _ = await engine.scan(ScanContext())

        XCTAssertEqual(probe.finished, 6, "every scanner ran")
        XCTAssertLessThanOrEqual(probe.maxActive, 2)
    }

    func testDefaultWorkerLimitIsCoresCappedAtFour() {
        XCTAssertEqual(ScanEngine.defaultWorkerLimit(cores: 10), 4)
        XCTAssertEqual(ScanEngine.defaultWorkerLimit(cores: 2), 2)
        XCTAssertEqual(ScanEngine.defaultWorkerLimit(cores: 0), 1)
    }

    /// Owner decision (REQ-SCN-02): a scan the user starts runs at utility priority so it is
    /// quick; automatic scans run at background priority.
    func testUserStartedScansRunAtUtilityPriority() async {
        let recorder = PriorityRecorder()
        let engine = ScanEngine(scanners: [recorder], workerLimit: 4)

        _ = await engine.scan(ScanContext(trigger: .user))

        XCTAssertEqual(recorder.priorities, [.utility])
    }

    func testAutomaticScansRunAtBackgroundPriority() async {
        let recorder = PriorityRecorder()
        let engine = ScanEngine(scanners: [recorder], workerLimit: 4)

        _ = await engine.scan(ScanContext(trigger: .automatic))

        XCTAssertEqual(recorder.priorities, [.background])
    }

    func testProgressNeverGoesBackAndEndsAtOne() async {
        let engine = ScanEngine(scanners: [StubScanner(items: []), StubScanner(items: []), StubScanner(items: [])], workerLimit: 4)
        let values = Mutex<[Double]>([])

        _ = await engine.scan(ScanContext()) { value in values.withLock { $0.append(value) } }

        let seen = values.withLock { $0 }
        XCTAssertEqual(seen.last, 1)
        XCTAssertEqual(seen, seen.sorted(), "progress only moves forward")
    }

    func testAnEngineWithNoScannersReportsAnEmptyFinishedScan() async {
        let engine = ScanEngine(scanners: [], workerLimit: 4)
        let values = Mutex<[Double]>([])

        let merged = await engine.scan(ScanContext()) { value in values.withLock { $0.append(value) } }

        XCTAssertTrue(merged.items.isEmpty)
        XCTAssertEqual(merged.warnings, [])
        XCTAssertEqual(values.withLock { $0 }, [1], "progress still ends at one")
    }

    func testCancellingStopsTheScanPromptlyAndSaysSo() async {
        let blocking = BlockingScanner()
        let engine = ScanEngine(scanners: [StubScanner(items: [item("/a", 10)]), blocking], workerLimit: 4)
        let task = Task { await engine.scan(ScanContext()) }
        let started = await blocking.waitUntilStarted()
        XCTAssertTrue(started, "the blocking scanner must be running before the cancel")

        task.cancel()
        let merged = await task.value

        XCTAssertTrue(blocking.sawCancellation)
        XCTAssertEqual(merged.warnings, [ScanEngine.cancelledWarning])
    }
}

/// Counts how many probe scanners run at the same time.
private final class ConcurrencyProbe: Sendable {
    private struct State {
        var active = 0
        var maxActive = 0
        var finished = 0
    }

    private let state = Mutex(State())

    var maxActive: Int { state.withLock { $0.maxActive } }
    var finished: Int { state.withLock { $0.finished } }

    func enter() {
        state.withLock { state in
            state.active += 1
            state.maxActive = max(state.maxActive, state.active)
        }
    }

    func leave() {
        state.withLock { state in
            state.active -= 1
            state.finished += 1
        }
    }
}

private struct ProbeScanner: Scanning {
    let name = "probe"
    let probe: ConcurrencyProbe

    func scan(_ context: ScanContext, progress: @escaping @Sendable (Double) -> Void) async -> ScanReport {
        probe.enter()
        // Stay busy long enough for other workers to start if the limit allowed them to.
        try? await Task.sleep(for: .milliseconds(20))
        probe.leave()
        return ScanReport(
            module: name, items: [], startedAt: Date(timeIntervalSince1970: 1_000),
            finishedAt: Date(timeIntervalSince1970: 1_010)
        )
    }
}

/// Records the priority each scan was started with.
private final class PriorityRecorder: Scanning {
    let name = "priority"
    private let recorded = Mutex<[TaskPriority?]>([])

    var priorities: [TaskPriority?] { recorded.withLock { $0 } }

    func scan(_ context: ScanContext, progress: @escaping @Sendable (Double) -> Void) async -> ScanReport {
        let priority = Task.basePriority
        recorded.withLock { $0.append(priority) }
        return ScanReport(
            module: name, items: [], startedAt: Date(timeIntervalSince1970: 1_000),
            finishedAt: Date(timeIntervalSince1970: 1_010)
        )
    }
}
