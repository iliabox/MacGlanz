// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// SPEC-015 REQ-HST-02/06: diffing two snapshots reports added / removed / grown / shrunken.
final class DiskDifferTests: XCTestCase {
    private let differ = DiskDiffer()

    private func snapshot(_ entries: [(String, Int64)], at time: TimeInterval = 1_000) -> DiskSnapshot {
        DiskSnapshot(
            takenAt: Date(timeIntervalSince1970: time),
            entries: entries.map { PathSize(path: $0.0, size: $0.1) }.sorted { $0.path < $1.path }
        )
    }

    func testDiffReportsAddedRemovedGrownAndShrunken() {
        let older = snapshot([("/a/x", 1_000_000_000), ("/a/y", 500), ("/b/z", 100)])
        let newer = snapshot([("/a/x", 3_000_000_000), ("/a/y", 500), ("/c/w", 2_000_000_000)], at: 2_000)

        let diff = differ.diff(older, newer)

        XCTAssertEqual(diff.grown, [DiskDiff.Change(path: "/a/x", delta: 2_000_000_000)])
        XCTAssertEqual(diff.added, [PathSize(path: "/c/w", size: 2_000_000_000)])
        XCTAssertEqual(diff.removed, [PathSize(path: "/b/z", size: 100)])
        XCTAssertTrue(diff.shrunken.isEmpty)
    }

    func testShrunkenKeepsTheNegativeDeltaAndChangesSortByMagnitude() {
        let older = snapshot([("/big", 900), ("/small", 10)])
        let newer = snapshot([("/big", 100), ("/small", 5)], at: 2_000)

        let diff = differ.diff(older, newer)

        XCTAssertEqual(diff.shrunken, [
            DiskDiff.Change(path: "/big", delta: -800),
            DiskDiff.Change(path: "/small", delta: -5)
        ])
        XCTAssertTrue(diff.grown.isEmpty)
    }

    func testIdenticalSnapshotsProduceAnEmptyDiff() {
        let entries: [(String, Int64)] = [("/a", 1), ("/b", 2)]
        let diff = differ.diff(snapshot(entries), snapshot(entries, at: 2_000))

        XCTAssertEqual(diff, DiskDiff(added: [], removed: [], grown: [], shrunken: []))
    }

    func testFirstScanWithNoPreviousSnapshotAddsEverything() {
        let newer = snapshot([("/a", 1), ("/b", 2)] as [(String, Int64)], at: 2_000)

        let diff = differ.diff(snapshot([]), newer)

        XCTAssertEqual(diff.added, [PathSize(path: "/a", size: 1), PathSize(path: "/b", size: 2)])
        XCTAssertTrue(diff.removed.isEmpty)
    }

    func testEmptyNewerSnapshotRemovesEverything() {
        let older = snapshot([("/a", 1), ("/b", 2)] as [(String, Int64)])

        let diff = differ.diff(older, snapshot([], at: 2_000))

        XCTAssertEqual(diff.removed, [PathSize(path: "/a", size: 1), PathSize(path: "/b", size: 2)])
        XCTAssertTrue(diff.added.isEmpty)
    }

    /// REQ-HST-06: the diff is one linear pass over the sorted entries, so 100k entries stay fast.
    func testHundredThousandEntriesDiffInOnePass() {
        var oldEntries: [(String, Int64)] = []
        var newEntries: [(String, Int64)] = []
        for index in 0..<100_000 {
            let path = "/f\(index)"
            if index.isMultiple(of: 2) {
                oldEntries.append((path, Int64(index)))
                newEntries.append((path, Int64(index) + 1))
            } else {
                oldEntries.append((path, Int64(index)))
            }
        }
        for index in 0..<50_000 { newEntries.append(("/new\(index)", Int64(index))) }

        let diff = differ.diff(snapshot(oldEntries), snapshot(newEntries, at: 2_000))

        XCTAssertEqual(diff.grown.count, 50_000)
        XCTAssertEqual(diff.removed.count, 50_000)
        XCTAssertEqual(diff.added.count, 50_000)
    }
}
