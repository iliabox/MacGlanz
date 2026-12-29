// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// SPEC-015 REQ-HST-02/03: a diff grouped by top-level folder, with the total change.
final class ChangesSummaryTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    func testGroupsChangesByTopLevelFolderWithTotalDelta() {
        let diff = DiskDiff(
            added: [PathSize(path: "/Users/test/Downloads/new.zip", size: 2_000_000_000)],
            removed: [PathSize(path: "/Users/test/Documents/old.pdf", size: 500_000_000)],
            grown: [DiskDiff.Change(path: "/Users/test/Library/Caches/app/cache.db", delta: 4_000_000_000)],
            shrunken: [DiskDiff.Change(path: "/Users/test/Downloads/big.dmg", delta: -1_000_000_000)]
        )
        let summary = ChangesSummary.summarize(diff, home: home)
        XCTAssertEqual(summary.totalDelta, 4_500_000_000)
        XCTAssertEqual(summary.folders.map(\.folder), ["Library", "Downloads", "Documents"])
        XCTAssertEqual(summary.folders[0].delta, 4_000_000_000)
        XCTAssertEqual(summary.folders[1].delta, 1_000_000_000, "added and shrunken in one folder net out")
        XCTAssertEqual(summary.folders[1].changes.map(\.path), [
            "/Users/test/Downloads/new.zip", "/Users/test/Downloads/big.dmg"
        ], "changes inside a folder sort by |delta| descending")
    }

    func testPathsOutsideHomeGroupUnderTheirFullPath() {
        let diff = DiskDiff(
            added: [PathSize(path: "/Applications/Extra.app", size: 10)],
            removed: [], grown: [], shrunken: []
        )
        let summary = ChangesSummary.summarize(diff, home: home)
        XCTAssertEqual(summary.folders.map(\.folder), ["/Applications/Extra.app"])
        XCTAssertEqual(summary.totalDelta, 10)
    }

    func testEmptyDiffSummarizesToZeroWithNoFolders() {
        let summary = ChangesSummary.summarize(DiskDiff(added: [], removed: [], grown: [], shrunken: []), home: home)
        XCTAssertEqual(summary.totalDelta, 0)
        XCTAssertEqual(summary.folders, [])
    }

    /// Two snapshots can differ by tens of thousands of files. Copying a folder's list for every
    /// change took seconds for these; the bound is many times what it takes now.
    func testGroupingTensOfThousandsOfChangesIsQuick() {
        let added = (0..<50_000).map { PathSize(path: "/Users/test/Downloads/file-\($0)", size: 1) }
        let diff = DiskDiff(added: added, removed: [], grown: [], shrunken: [])

        let took = ContinuousClock().measure { _ = ChangesSummary.summarize(diff, home: home) }

        XCTAssertLessThan(took, .seconds(2))
    }
}
