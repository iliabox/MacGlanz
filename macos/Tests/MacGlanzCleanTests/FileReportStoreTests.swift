// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import TestingUtilities
import XCTest

/// SPEC-011 §10: stored scan reports, so `clean --report <id>` can reference a past scan.
final class FileReportStoreTests: XCTestCase {
    private func report(_ module: String = "stub") -> ScanReport {
        ScanReport(
            module: module, items: [],
            startedAt: Date(timeIntervalSince1970: 1_700_000_000), finishedAt: Date(timeIntervalSince1970: 1_700_000_010)
        )
    }

    private func store(_ fileStore: MockFileStore) -> FileReportStore {
        FileReportStore(folderURL: URL(filePath: "/reports"), store: fileStore)
    }

    func testSaveThenReadByIdRoundTrips() throws {
        let fileStore = MockFileStore()
        let store = store(fileStore)
        let id = try store.save(report())
        let read = try XCTUnwrap(try store.report(id: id))
        XCTAssertEqual(read, report())
        XCTAssertNil(try store.report(id: UUID()))
    }

    func testReportsAreNewestFirstAndMissingFolderReadsAsEmpty() throws {
        let fileStore = MockFileStore()
        let store = store(fileStore)
        XCTAssertEqual(try store.reports(), [])
        let older = ScanReport(
            module: "a", items: [], startedAt: Date(timeIntervalSince1970: 1), finishedAt: Date(timeIntervalSince1970: 2)
        )
        let newer = ScanReport(
            module: "b", items: [], startedAt: Date(timeIntervalSince1970: 3), finishedAt: Date(timeIntervalSince1970: 4)
        )
        _ = try store.save(older)
        _ = try store.save(newer)
        XCTAssertEqual(try store.reports().map(\.module), ["b", "a"])
    }

    func testSavingDropsReportsOlderThanTheRetention() throws {
        let store = store(MockFileStore())
        func report(onDay number: Double) -> ScanReport {
            let time = Date(timeIntervalSince1970: number * 86_400)
            return ScanReport(module: "day \(Int(number))", items: [], startedAt: time, finishedAt: time)
        }
        _ = try store.save(report(onDay: 0))
        _ = try store.save(report(onDay: 2))
        _ = try store.save(report(onDay: 91))

        XCTAssertEqual(try store.reports().map(\.module), ["day 91", "day 2"])
    }

    func testFilesOnDiskArePlainJSONWithISO8601Dates() throws {
        let fileStore = MockFileStore()
        let store = store(fileStore)
        let id = try store.save(report())
        let written = try XCTUnwrap(fileStore.written.first { $0.url.lastPathComponent == "\(id.uuidString).json" })
        let text = String(bytes: written.data, encoding: .utf8) ?? ""
        XCTAssertTrue(text.contains("\"finishedAt\":\"2023-11-14T22:13:30Z\""), text)
    }
}
