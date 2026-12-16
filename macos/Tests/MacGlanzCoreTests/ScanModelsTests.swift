// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// SPEC-003 REQ-SCAN-04: the report model.
final class ScanModelsTests: XCTestCase {
    func testReportSurvivesAJSONRoundTripAndTotalsItsItems() throws {
        let items = [
            ScanItem(path: URL(filePath: "/Users/test/Library/Caches/a"), size: 10, category: .systemJunk, ruleID: "a.b",
                     discoveredAt: Date(timeIntervalSince1970: 1_000)),
            ScanItem(path: URL(filePath: "/Users/test/Movies/b.mov"), size: 90, category: .largeOldFiles,
                     discoveredAt: Date(timeIntervalSince1970: 1_000))
        ]
        let report = ScanReport(
            module: "smart-scan", items: items, startedAt: Date(timeIntervalSince1970: 1_000),
            finishedAt: Date(timeIntervalSince1970: 1_005), warnings: ["Full Disk Access missing"]
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let decoded = try decoder.decode(ScanReport.self, from: encoder.encode(report))

        XCTAssertEqual(decoded, report)
        XCTAssertEqual(decoded.totalBytes, 100)
    }
}
