// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization
import TestingUtilities
import XCTest

@testable import MacGlanzUI

/// SPEC-018 REQ-CLD-04: evicting one item calls the OS eviction for exactly that item and logs
/// it; the analysis itself is read-only.
@MainActor
final class CloudStorageUITests: XCTestCase {
    private final class StubAnalyzer: CloudStorageAnalyzing {
        let report: CloudStorageReport
        init(_ report: CloudStorageReport) { self.report = report }
        func analyze(home: URL) async -> CloudStorageReport { report }
    }

    private final class SpyEvictor: CloudEvicting, @unchecked Sendable {
        private let state = Mutex<(evicted: [URL], fail: Bool)>(([], false))
        var evicted: [URL] { state.withLock { $0.evicted } }
        var fail: Bool {
            get { state.withLock { $0.fail } }
            set { state.withLock { $0.fail = newValue } }
        }
        func evict(_ url: URL) throws {
            if state.withLock({ $0.fail }) { throw MacGlanzError.evictFailed(url, underlying: "in use") }
            state.withLock { $0.evicted.append(url) }
        }
    }

    private func makeModel(report: CloudStorageReport, evictor: SpyEvictor) throws -> (AppModel, SpyAuditLog) {
        let fixture = JunkFixture(cloudAnalyzer: StubAnalyzer(report), cloudEvictor: evictor)
        return (try fixture.makeModel(), fixture.audit)
    }

    private func sampleReport() -> CloudStorageReport {
        CloudStorageReport(folders: [CloudFolderReport(
            provider: "iCloud Drive",
            path: "/Users/test/Library/Mobile Documents/com~apple~CloudDocs",
            localBytes: 3_000, onlineOnlyBytes: 5_000, fileCount: 3, reclaimableBytes: 3_000,
            subfolders: [],
            evictableItems: [
                CloudItem(path: "/Users/test/Library/Mobile Documents/com~apple~CloudDocs/a.pdf", size: 2_000, onlineOnly: false),
                CloudItem(path: "/Users/test/Library/Mobile Documents/com~apple~CloudDocs/b.pdf", size: 1_000, onlineOnly: false)
            ]
        )])
    }

    func testAnalysisIsReadOnlyAndLoadsIntoTheModel() async throws {
        let evictor = SpyEvictor()
        let (model, _) = try makeModel(report: sampleReport(), evictor: evictor)
        await model.cloud.runCloudStorageAnalysis()
        XCTAssertEqual(model.cloud.cloudReport?.folders.count, 1)
        XCTAssertEqual(model.cloud.cloudReport?.folders.first?.localBytes, 3_000)
        XCTAssertEqual(evictor.evicted, []) // the analysis never evicts
    }

    func testEvictCallsTheOSForExactlyOneItemAndLogsIt() throws {
        let evictor = SpyEvictor()
        let (model, audit) = try makeModel(report: sampleReport(), evictor: evictor)
        let item = CloudItem(path: "/Users/test/Library/Mobile Documents/com~apple~CloudDocs/a.pdf", size: 2_000, onlineOnly: false)
        model.cloud.evictCloudItem(item)
        XCTAssertEqual(evictor.evicted, [URL(filePath: item.path)])
        let events = audit.recorded.filter { $0.type == .cloudItemEvicted }
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.details["path"], item.path)
        XCTAssertNil(model.cloud.cloudEvictError)
    }

    func testEvictRefusalIsShownAndLoggedButDoesNotTouchOthers() throws {
        let evictor = SpyEvictor()
        evictor.fail = true
        let (model, audit) = try makeModel(report: sampleReport(), evictor: evictor)
        model.cloud.evictCloudItem(CloudItem(path: "/Users/test/x.pdf", size: 1, onlineOnly: false))
        XCTAssertEqual(evictor.evicted, []) // the OS refused; nothing else was evicted either
        XCTAssertNotNil(model.cloud.cloudEvictError)
        XCTAssertEqual(audit.recorded.filter { $0.type == .cloudItemEvicted }.first?.details["result"], "failed")
    }

    func testEmptyReportMeansTheEmptyState() async throws {
        let evictor = SpyEvictor()
        let (model, _) = try makeModel(report: CloudStorageReport(), evictor: evictor)
        await model.cloud.runCloudStorageAnalysis()
        XCTAssertTrue(model.cloud.cloudReport?.folders.isEmpty == true)
    }
}
