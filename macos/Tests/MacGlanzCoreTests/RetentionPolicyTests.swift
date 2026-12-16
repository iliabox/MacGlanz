// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// SPEC-015 REQ-HST-04: keep the newest 30 daily + 12 weekly snapshots.
/// `now` is Friday 2027-01-15 09:46:40 UTC, so the day/hour offsets below never cross an ISO week boundary.
final class RetentionPolicyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func snap(at date: Date) -> DiskSnapshot {
        DiskSnapshot(takenAt: date, entries: [PathSize(path: "/a", size: 1)])
    }

    private func days(_ offsets: some Collection<Int>) -> [DiskSnapshot] {
        offsets.map { snap(at: now.addingTimeInterval(-Double($0) * 86_400)) }
    }

    private func weeks(_ offsets: some Collection<Int>) -> [DiskSnapshot] {
        offsets.map { snap(at: now.addingTimeInterval(-Double($0) * 7 * 86_400)) }
    }

    func testKeepsThirtyDailyPlusTwelveWeekly() {
        let daily = days(0..<30)
        let weekly = weeks(5...19)

        let kept = RetentionPolicy.default.select(daily + weekly)

        let expected = (daily + Array(weekly.prefix(12))).sorted { $0.takenAt > $1.takenAt }
        XCTAssertEqual(kept, expected)
        XCTAssertEqual(kept.count, 42)
    }

    func testKeepsEverythingWhenFewerThanTheCaps() {
        let snapshots = days(0..<5)

        let kept = RetentionPolicy.default.select(Array(snapshots.reversed()))

        XCTAssertEqual(kept, snapshots.sorted { $0.takenAt > $1.takenAt })
    }

    /// 35 snapshots at hourly offsets from Friday 09:46 all lie in one ISO week: 30 daily + 1 weekly.
    func testDailyCapKeepsOnlyTheNewestThirtyPlusOneWeeklyOfTheRest() {
        let snapshots = (0..<35).map { snap(at: now.addingTimeInterval(-Double($0) * 3_600)) }

        let kept = RetentionPolicy.default.select(snapshots)

        XCTAssertEqual(kept.count, 31)
        XCTAssertEqual(kept.first?.takenAt, snapshots.first?.takenAt)
    }

    func testResultIsNewestFirstRegardlessOfInputOrder() {
        let snapshots = days(0..<3)

        let kept = RetentionPolicy(daily: 3, weekly: 0).select(Array(snapshots.reversed()))

        XCTAssertEqual(kept.map(\.takenAt), snapshots.sorted { $0.takenAt > $1.takenAt }.map(\.takenAt))
    }
}
