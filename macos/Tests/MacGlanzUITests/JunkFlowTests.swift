// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-004 REQ-JNK-04 through the UI model: scan → categories → confirm → clean → result → undo.
/// The file tree is in memory and the Trash is a spy, so nothing real is touched.
@MainActor
final class JunkFlowTests: XCTestCase {
    private func makeModel(trash: SpyTrashService) throws -> AppModel {
        let items = JunkFixture.defaultItems.filter { $0.ruleID != "xcode.archives" }
        return try JunkFixture(items: items, trash: trash).makeModel()
    }

    func testCategoriesComeFromRuleFilesAndBrowserCachesStartUnchecked() throws {
        let model = try makeModel(trash: SpyTrashService())
        XCTAssertEqual(model.cleanup.junk.map(\.id), ["xcode", "browsers", "tmp"])
        XCTAssertEqual(model.cleanup.junkSelection, ["xcode", "tmp"])
        XCTAssertEqual(model.cleanup.totalJunkSize, 0, "nothing is known before the scan")
    }

    func testScanFillsCategorySizes() async throws {
        let model = try makeModel(trash: SpyTrashService())
        await model.smartScan.scan()
        XCTAssertEqual(model.cleanup.junk.map(\.size), [3_000, 500, 0])
        XCTAssertEqual(model.smartScan.scanPhase, .finished(reclaimable: 3_500))
        XCTAssertEqual(model.cleanup.selectedJunkSize, 3_000)
    }

    func testCleanMovesOnlySelectedCategoriesAfterConfirmation() async throws {
        let trash = SpyTrashService()
        let model = try makeModel(trash: trash)
        await model.smartScan.scan()
        model.cleanup.requestCleanJunk()
        XCTAssertTrue(trash.calls.moved.isEmpty, "asking for confirmation moves nothing")

        await model.cleanup.cleanSelectedJunk()

        XCTAssertEqual(trash.calls.moved.map(\.lastPathComponent), ["App-abc"])
        guard case .finished(let operation) = model.cleanPhase else { return XCTFail("expected a clean result") }
        XCTAssertEqual(operation.freedBytes, 3_000)
        XCTAssertEqual(model.cleanup.junk.map(\.size), [0, 500, 0])

        model.session.dismissCleanResult()
        XCTAssertEqual(model.cleanPhase, .idle, "closing the result banner goes back to idle")
    }

    func testUndoRestoresAndScansAgain() async throws {
        let trash = SpyTrashService()
        let model = try makeModel(trash: trash)
        await model.smartScan.scan()
        await model.cleanup.cleanSelectedJunk()

        await model.undoLastClean()

        XCTAssertEqual(trash.calls.restored.map(\.lastPathComponent), ["App-abc"])
        XCTAssertEqual(model.cleanPhase, .undone(failures: 0))
        XCTAssertEqual(model.cleanup.junk.map(\.size), [3_000, 500, 0])
    }
}
