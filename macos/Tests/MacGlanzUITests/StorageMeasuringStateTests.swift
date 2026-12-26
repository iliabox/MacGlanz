// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-005 REQ-STO-10: the Storage card says that the categories are still being measured.
@MainActor
final class StorageMeasuringStateTests: XCTestCase {
    /// Slow enough for the test to look while the walk runs.
    private struct SlowDiskIndex: DiskIndexing {
        func size(of path: URL) -> Int64 {
            Thread.sleep(forTimeInterval: 0.05)
            return 0
        }
    }

    func testItIsMeasuringOnlyWhileTheCategoriesAreWalked() async throws {
        let model = try JunkFixture(diskIndex: SlowDiskIndex()).makeModel()
        XCTAssertFalse(model.disk.isMeasuringStorage)

        let run = Task { await model.disk.computeStorageCategories() }
        while !model.disk.isMeasuringStorage && model.disk.storageCategories == nil { await Task.yield() }
        XCTAssertTrue(model.disk.isMeasuringStorage)
        XCTAssertNil(model.disk.storageCategories)
        await run.value

        XCTAssertFalse(model.disk.isMeasuringStorage)
        XCTAssertNotNil(model.disk.storageCategories)
    }
}
