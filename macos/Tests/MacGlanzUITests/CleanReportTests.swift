// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

@MainActor
final class CleanReportTests: XCTestCase {
    private func operation(_ results: [CleanResult]) -> CleanOperation {
        CleanOperation(startedAt: Date(), finishedAt: Date(), dryRun: false, results: results)
    }

    private let item = JunkFixture.item("/Users/test/Library/Caches/a", 1_000, "safari.cache")
    private var moved: CleanResult { .moved(item, to: URL(filePath: "/Users/test/.Trash/a")) }
    private var failed: CleanResult { .failed(item, error: "no permission") }
    private var skipped: CleanResult { .skipped(item, .inUse) }

    func testACleanThatMovedEverythingIsASuccess() {
        let report = CleanReport(operation([moved]))

        XCTAssertFalse(report.isWarning)
        XCTAssertEqual(report.text, loc("Moved to the Trash: \(Int64(1_000).byteString)"))
    }

    func testARefusedUninstallIsAWarningThatSaysWhy() {
        let report = CleanReport(operation([failed]))

        XCTAssertTrue(report.isWarning)
        XCTAssertEqual(report.text, [
            loc("Nothing was moved to the Trash."),
            loc("Could not be moved: \(1). macOS may not allow it, for example when an item belongs to another user.")
        ].joined(separator: "\n"))
    }

    func testFailuresAreCountedNextToWhatMoved() {
        let report = CleanReport(operation([moved, failed, failed]))

        XCTAssertFalse(report.isWarning)
        XCTAssertEqual(report.text, [
            loc("Moved to the Trash: \(Int64(1_000).byteString)"),
            loc("Could not be moved: \(2). macOS may not allow it, for example when an item belongs to another user.")
        ].joined(separator: "\n"))
    }

    func testSkippedItemsAreMentioned() {
        let report = CleanReport(operation([moved, skipped]))

        XCTAssertEqual(report.text, [
            loc("Moved to the Trash: \(Int64(1_000).byteString)"),
            loc("Some items were skipped or could not be moved.")
        ].joined(separator: "\n"))
    }
}
