// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-001 REQ-SAF-06 / SPEC-009 REQ-PRV-05: the Shredder is off by
/// default; once turned on it works on one selected file, after two confirmations, never on a
/// protected path and never in dry-run mode. Tests use a spy; nothing is shredded.
@MainActor
final class ShredTests: XCTestCase {
    private static let video = ScanItem(path: URL(filePath: "/Users/test/Movies/old.mov"), size: 900, category: .largeOldFiles)

    private func model(_ fixture: JunkFixture, enabled: Bool) async throws -> AppModel {
        let model = try fixture.makeModel()
        await model.smartScan.scan()
        if enabled { model.settings.setAllowsShredding(true) }
        return model
    }

    private func fileID(_ model: AppModel) throws -> String {
        try XCTUnwrap(model.largeFiles.files.first { $0.name == "old.mov" }?.id)
    }

    func testOffByDefault() async throws {
        let fixture = JunkFixture(items: [Self.video])
        let model = try await model(fixture, enabled: false)
        XCTAssertFalse(model.settings.allowsShredding)

        model.shredder.requestShred(fileID: try fileID(model))

        XCTAssertNil(model.pendingConfirmation)
    }

    func testTwoConfirmationsThenOneFileIsShredded() async throws {
        let fixture = JunkFixture(items: [Self.video])
        let model = try await model(fixture, enabled: true)

        model.shredder.requestShred(fileID: try fileID(model))
        let first = try XCTUnwrap(model.pendingConfirmation)
        XCTAssertEqual(first.kind, .shredFile(path: "/Users/test/Movies/old.mov", confirmedOnce: false))
        model.confirm(first)
        let second = try XCTUnwrap(model.pendingConfirmation, "a second question follows")
        XCTAssertEqual(second.kind, .shredFile(path: "/Users/test/Movies/old.mov", confirmedOnce: true))
        XCTAssertTrue(second.isDestructive)
        XCTAssertEqual(fixture.shredder.shredded, [], "nothing happens before the second yes")

        await model.shredder.shredFile(path: "/Users/test/Movies/old.mov")

        XCTAssertEqual(fixture.shredder.shredded, [Self.video.path])
        XCTAssertFalse(model.largeFiles.files.contains { $0.name == "old.mov" })
    }

    private struct StubFinder: SimilarPhotoFinding {
        let result: SimilarPhotoResult
        func status(ofRoot root: URL) -> PhotoFolderStatus { .searched }
        func find(roots: [URL], minSize: Int64) async -> SimilarPhotoResult { result }
    }

    /// SPEC-024 SOL-T03: the file is gone for good, so no screen keeps listing it.
    func testShreddedFileLeavesEveryList() async throws {
        let path = "/Users/test/Movies/old.mov"
        let junk = JunkFixture.item(path, 900, "xcode.archives")
        let photo = { (path: String) in
            SimilarPhoto(path: URL(filePath: path).path, size: 900, width: 10, height: 10, hash: "h", iCloudPlaceholder: false)
        }
        let group = SimilarPhotoGroup(hash: "h", photos: [photo(path), photo("/Users/test/Movies/other.mov")])
        let fixture = JunkFixture(
            items: [junk, Self.video], similarPhotoFinder: StubFinder(result: SimilarPhotoResult(groups: [group]))
        )
        let model = try await model(fixture, enabled: true)
        await model.similarPhotos.findSimilarPhotos()
        XCTAssertEqual(model.cleanup.totalJunkSize, 900)

        await model.shredder.shredFile(path: path)

        XCTAssertEqual(model.cleanup.junkItems, [])
        XCTAssertEqual(model.cleanup.totalJunkSize, 0)
        XCTAssertEqual(model.similarPhotos.similarPhotoGroups, [], "one photo left is not a group")
    }

    func testNotInDryRunAndNotOnAProtectedPath() async throws {
        let system = ScanItem(path: URL(filePath: "/System/Library/big.bin"), size: 900, category: .largeOldFiles)
        let fixture = JunkFixture(items: [Self.video, system], preferences: InMemoryPreferencesStore(dryRun: true))
        let model = try await model(fixture, enabled: true)

        model.shredder.requestShred(fileID: try fileID(model))
        XCTAssertNil(model.pendingConfirmation, "a dry run removes nothing")

        model.settings.setDryRun(false)
        await model.shredder.shredFile(path: "/System/Library/big.bin")
        XCTAssertEqual(fixture.shredder.shredded, [])
    }

    /// SPEC-022 REQ-SEC-05: a refusal becomes a plain sentence, not a raw error.
    func testShredRefusalsBecomePlainSentences() {
        let path = URL(filePath: "/Users/test/Movies/old.mov")

        XCTAssertTrue(ShredderModel.shredFailureReason(MacGlanzError.hardLinked(path)).contains("another name"))
        XCTAssertTrue(ShredderModel.shredFailureReason(MacGlanzError.sparseFile(path)).contains("larger than the space"))
        XCTAssertTrue(ShredderModel.shredFailureReason(MacGlanzError.changedSinceCheck(path)).contains("changed"))
        XCTAssertFalse(ShredderModel.shredFailureReason(NSError(domain: "test", code: 1)).isEmpty,
                       "other errors keep the system's words")
    }
}
