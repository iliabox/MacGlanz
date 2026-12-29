// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-004 REQ-JNK-04 "Review (full item table)" and REQ-RUL-07: every item shows its path,
/// size and the rule that found it, and the user can leave single items out of the clean.
@MainActor
final class JunkReviewTests: XCTestCase {
    /// The review is read on every redraw and a category can hold thousands of files: the rows are
    /// sorted and described once, not each time.
    func testReadingTheReviewAgainDoesNotSortItAgain() async throws {
        let items = (0..<5_000).map {
            JunkFixture.item("/Users/test/Library/Developer/Xcode/DerivedData/file-\($0)", Int64($0 % 100), "xcode.derived-data")
        }
        let model = try JunkFixture(items: items).makeModel()
        await model.smartScan.scan()
        let clock = ContinuousClock()

        let first = clock.measure { _ = model.cleanup.reviewItems(in: "xcode") }
        let again = clock.measure { for _ in 0..<3 { _ = model.cleanup.reviewItems(in: "xcode") } }

        XCTAssertLessThan(again, first)
    }

    func testReviewListsACategoryLargestFirstWithPathSizeAndRule() async throws {
        let model = try JunkFixture().makeModel()
        await model.smartScan.scan()

        let review = model.cleanup.reviewItems(in: "xcode")

        XCTAssertEqual(review.map(\.displayPath), [
            "~/Library/Developer/Xcode/DerivedData/App-abc",
            "~/Library/Developer/Xcode/Archives/Old.xcarchive"
        ])
        XCTAssertEqual(review.map(\.size), [3_000, 1_000])
        XCTAssertEqual(review.map(\.ruleID), ["xcode.derived-data", "xcode.archives"])
        XCTAssertEqual(review.map(\.ruleSummary), ["Xcode build products", "Old Xcode archives"])
        XCTAssertTrue(review.allSatisfy(\.isIncluded), "every item starts checked")
    }

    func testUncheckedItemIsLeftOutOfTheSizes() async throws {
        let model = try JunkFixture().makeModel()
        await model.smartScan.scan()
        let archive = try XCTUnwrap(model.cleanup.reviewItems(in: "xcode").last)

        model.cleanup.setJunkItem(archive.id, included: false)

        XCTAssertFalse(model.cleanup.isJunkItemIncluded(archive.id))
        XCTAssertEqual(model.cleanup.junk.first { $0.id == "xcode" }?.size, 3_000)
        XCTAssertEqual(model.cleanup.selectedJunkSize, 3_000)
        XCTAssertEqual(model.cleanup.reviewItems(in: "xcode").map(\.isIncluded), [true, false], "unchecked items stay listed")
    }

    func testCleanMovesOnlyCheckedItems() async throws {
        let fixture = JunkFixture()
        let model = try fixture.makeModel()
        await model.smartScan.scan()
        let archive = try XCTUnwrap(model.cleanup.reviewItems(in: "xcode").last)
        model.cleanup.setJunkItem(archive.id, included: false)

        await model.cleanup.cleanSelectedJunk()

        XCTAssertEqual(fixture.trash.calls.moved.map(\.lastPathComponent), ["App-abc"])
        XCTAssertEqual(model.cleanup.reviewItems(in: "xcode").map(\.displayPath), ["~/Library/Developer/Xcode/Archives/Old.xcarchive"])
    }

    func testCheckingAnItemAgainPutsItBack() async throws {
        let model = try JunkFixture().makeModel()
        await model.smartScan.scan()
        let archive = try XCTUnwrap(model.cleanup.reviewItems(in: "xcode").last)
        model.cleanup.setJunkItem(archive.id, included: false)

        model.cleanup.setJunkItem(archive.id, included: true)

        XCTAssertEqual(model.cleanup.selectedJunkSize, 4_000)
    }

    func testANewScanStartsWithEveryItemChecked() async throws {
        let model = try JunkFixture().makeModel()
        await model.smartScan.scan()
        model.cleanup.setJunkItem(try XCTUnwrap(model.cleanup.reviewItems(in: "xcode").last).id, included: false)

        await model.smartScan.scan()

        XCTAssertTrue(model.cleanup.reviewItems(in: "xcode").allSatisfy(\.isIncluded))
        XCTAssertEqual(model.cleanup.selectedJunkSize, 4_000)
    }

    /// SPEC-021 REQ-TMP-04/05: a tmp item the scan marked in use is listed with its skip
    /// reason, stays unchecked even when re-checked, and is never cleaned.
    func testSkippedTmpItemIsListedWithReasonAndNeverCleaned() async throws {
        let trash = SpyTrashService()
        let lock = JunkFixture.item("/tmp/lock", 100, "tmp.private-tmp", skipReason: .inUse)
        let model = try JunkFixture(items: [lock], trash: trash).makeModel()
        await model.smartScan.scan()

        let review = model.cleanup.reviewItems(in: "tmp")
        XCTAssertEqual(review.count, 1)
        XCTAssertEqual(review.first?.skipReason, .inUse)
        XCTAssertFalse(review.first?.isIncluded ?? true, "skipped items start unchecked")

        model.cleanup.setJunkItem(review[0].id, included: true)
        XCTAssertFalse(model.cleanup.isJunkItemIncluded(review[0].id), "a skipped item can never be checked")
        XCTAssertEqual(model.cleanup.junk.first { $0.id == "tmp" }?.size, 0, "skipped files do not count as reclaimable")

        await model.cleanup.cleanSelectedJunk()
        XCTAssertTrue(trash.calls.moved.isEmpty, "an in-use file must never reach the Trash")
    }

    /// SPEC-021 REQ-TMP-05/06: a cleanable tmp item is offered and moves to the Trash on Clean.
    func testCleanableTmpItemIsMovedToTrash() async throws {
        let trash = SpyTrashService()
        let free = JunkFixture.item("/tmp/free", 100, "tmp.private-tmp")
        let model = try JunkFixture(items: [free], trash: trash).makeModel()
        await model.smartScan.scan()

        let review = model.cleanup.reviewItems(in: "tmp")
        XCTAssertEqual(review.first?.skipReason, nil)
        XCTAssertTrue(review.first?.isIncluded ?? false)

        await model.cleanup.cleanSelectedJunk()

        XCTAssertEqual(trash.calls.moved.map(\.lastPathComponent), ["free"])
    }
}
