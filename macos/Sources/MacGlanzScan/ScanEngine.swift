// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// Smart Scan (SPEC-003): runs every scan module, at most `workerLimit` at a time, at utility
/// priority when the user started the scan and background priority otherwise (REQ-SCN-02),
/// streams one overall progress value and stops promptly
/// when its task is cancelled (REQ-SCN-03), then merges the reports into one (REQ-SCN-01).
/// It is itself a `Scanning`, so the UI does not know how many modules there are.
public final class ScanEngine: Scanning {
    /// Added to the merged report when the scan was cancelled; its items are then incomplete.
    public static let cancelledWarning = "Scan cancelled"
    public let name = "smart-scan"

    private let scanners: [any Scanning]
    private let workerLimit: Int
    private let clock: any Clock

    public init(scanners: [any Scanning], workerLimit: Int, clock: any Clock = SystemClock()) {
        self.scanners = scanners
        self.workerLimit = max(1, workerLimit)
        self.clock = clock
    }

    /// Owner decision: a scan the user started should be quick; automatic scans stay out of the way.
    public static func priority(for trigger: ScanTrigger) -> TaskPriority {
        switch trigger {
        case .user: .utility
        case .automatic: .background
        }
    }

    /// min(cores, 4), and at least one (REQ-SCN-02).
    public static func defaultWorkerLimit(cores: Int) -> Int {
        max(1, min(cores, 4))
    }

    public func scan(_ context: ScanContext, progress: @escaping @Sendable (Double) -> Void) async -> ScanReport {
        let tracker = ProgressTracker(count: scanners.count, report: progress)
        var reports = [ScanReport?](repeating: nil, count: scanners.count)
        let priority = Self.priority(for: context.trigger)
        await withTaskGroup(of: (Int, ScanReport).self) { group in
            var next = 0
            func startNext() {
                guard next < scanners.count, !Task.isCancelled else { return }
                let index = next
                let scanner = scanners[index]
                group.addTask(priority: priority) {
                    let report = await scanner.scan(context) { tracker.update(index, to: $0) }
                    tracker.update(index, to: 1)
                    return (index, report)
                }
                next += 1
            }
            for _ in 0..<workerLimit { startNext() }
            for await (index, report) in group {
                reports[index] = report
                startNext()
            }
        }
        var merged = Self.merge(reports.compactMap(\.self), clock: clock)
        if Task.isCancelled {
            merged = merged.addingWarning(Self.cancelledWarning)
        } else {
            tracker.finish()
        }
        return merged
    }

    /// One report for all modules: an item found by several modules in the same category
    /// counts once (the first module wins); items are sorted largest first.
    public static func merge(_ reports: [ScanReport], clock: any Clock = SystemClock()) -> ScanReport {
        var seen = Set<ItemKey>()
        var items: [ScanItem] = []
        for item in reports.flatMap(\.items) where seen.insert(ItemKey(item)).inserted {
            items.append(item)
        }
        let order = Dictionary(uniqueKeysWithValues: items.enumerated().map { ($1.id, $0) })
        items.sort { ($0.size, order[$1.id] ?? 0) > ($1.size, order[$0.id] ?? 0) }
        // A module that ran for several folders says the same thing each time.
        var told = Set<String>()
        let now = clock.now()
        return ScanReport(
            module: "smart-scan",
            items: items,
            startedAt: reports.map(\.startedAt).min() ?? now,
            finishedAt: reports.map(\.finishedAt).max() ?? now,
            warnings: reports.flatMap(\.warnings).filter { told.insert($0).inserted }
        )
    }

    private struct ItemKey: Hashable {
        let path: String
        let category: ScanCategory

        init(_ item: ScanItem) {
            path = PathMath.path(of: item.path)
            category = item.category
        }
    }
}

/// Overall progress is the average of every module's progress, and it never goes back.
private final class ProgressTracker: Sendable {
    private struct State {
        var fractions: [Double]
        var reported = 0.0
    }

    private let state: Mutex<State>
    private let report: @Sendable (Double) -> Void

    init(count: Int, report: @escaping @Sendable (Double) -> Void) {
        state = Mutex(State(fractions: Array(repeating: 0, count: count)))
        self.report = report
    }

    /// Reports inside the lock, so callers see the values in the order they were computed.
    func update(_ index: Int, to fraction: Double) {
        state.withLock { state in
            state.fractions[index] = max(state.fractions[index], min(max(fraction, 0), 1))
            let average = state.fractions.reduce(0, +) / Double(max(state.fractions.count, 1))
            guard average > state.reported else { return }
            state.reported = average
            report(average)
        }
    }

    func finish() {
        state.withLock { state in
            guard state.reported < 1 else { return }
            state.reported = 1
            report(1)
        }
    }
}

extension ScanReport {
    func addingWarning(_ warning: String) -> ScanReport {
        ScanReport(module: module, items: items, startedAt: startedAt, finishedAt: finishedAt, warnings: warnings + [warning])
    }
}
