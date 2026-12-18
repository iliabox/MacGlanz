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

    /// SPEC-022 REQ-SEC-03: reports stored by 1.1.0 have no `fileID`.
    func testOldReportWithoutIdentityDecodes() throws {
        let json = #"""
        {"id":"7B1F1B0E-0000-4000-8000-000000000001","path":"file:///Users/test/a","size":10,
         "category":"systemJunk","ruleID":"a.b","discoveredAt":"1970-01-01T00:16:40Z"}
        """#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let item = try decoder.decode(ScanItem.self, from: Data(json.utf8))

        XCTAssertNil(item.fileID)
        let withID = ScanItem(path: item.path, size: 1, category: .other, fileID: FileIdentity(device: 1, inode: 2))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        XCTAssertEqual(try decoder.decode(ScanItem.self, from: encoder.encode(withID)).fileID, withID.fileID)
    }
}
