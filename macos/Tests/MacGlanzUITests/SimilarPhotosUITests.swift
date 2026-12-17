// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest

@testable import MacGlanzUI

/// SPEC-017 REQ-PHO-03/04/06: nothing is marked automatically; marked copies — with their Live
/// Photo `.mov` companions — go to the Trash through the Cleaner, with History and audit.
@MainActor
final class SimilarPhotosUITests: XCTestCase {
    private final class StubFinder: SimilarPhotoFinding {
        let result: SimilarPhotoResult
        init(_ result: SimilarPhotoResult) { self.result = result }
        func find(roots: [URL], minSize: Int64) async -> SimilarPhotoResult { result }
    }

    private func group() -> SimilarPhotoGroup {
        SimilarPhotoGroup(hash: "abc", photos: [
            SimilarPhoto(path: "/Users/test/Pictures/IMG_1.heic", size: 2_000_000, width: 4032, height: 3024,
                         hash: "abc", iCloudPlaceholder: false, livePhotoCompanion: "/Users/test/Pictures/IMG_1.mov"),
            SimilarPhoto(path: "/Users/test/Pictures/IMG_2.heic", size: 1_900_000, width: 4032, height: 3024,
                         hash: "abc", iCloudPlaceholder: false)
        ])
    }

    private func makeModel() throws -> (AppModel, JunkFixture) {
        // The photo files must exist in the fixture's fake file system: the Cleaner checks them.
        let files = [
            JunkFixture.item("/Users/test/Pictures/IMG_1.heic", 2_000_000, "test.photos"),
            JunkFixture.item("/Users/test/Pictures/IMG_1.mov", 3_000_000, "test.photos"),
            JunkFixture.item("/Users/test/Pictures/IMG_2.heic", 1_900_000, "test.photos")
        ]
        let fixture = JunkFixture(items: files, similarPhotoFinder: StubFinder(SimilarPhotoResult(groups: [group()])))
        return (try fixture.makeModel(), fixture)
    }

    func testNothingIsMarkedAfterAFind() async throws {
        let (model, _) = try makeModel()
        await model.findSimilarPhotos()
        XCTAssertEqual(model.similarPhotoGroups.count, 1)
        XCTAssertTrue(model.similarPhotosToMove.isEmpty, "the person marks copies by hand (REQ-PHO-03)")
    }

    func testMarkedCopiesGoToTrashWithCompanionHistoryAndAudit() async throws {
        let (model, fixture) = try makeModel()
        await model.findSimilarPhotos()
        let marked = SimilarPhoto(path: "/Users/test/Pictures/IMG_2.heic", size: 1_900_000, width: 4032, height: 3024,
                                  hash: "abc", iCloudPlaceholder: false)
        model.toggleSimilarPhotoMark(SimilarPhoto(path: "/Users/test/Pictures/IMG_1.heic", size: 2_000_000, width: 4032,
                                                height: 3024, hash: "abc", iCloudPlaceholder: false,
                                                livePhotoCompanion: "/Users/test/Pictures/IMG_1.mov"))
        model.toggleSimilarPhotoMark(marked)
        XCTAssertEqual(model.similarPhotoGroups.count, 1)
        XCTAssertEqual(model.similarPhotoGroups.first?.photos.count, 2)
        XCTAssertTrue(model.isSimilarPhotoMarked(marked), "the mark must stick")
        let allPhotos = model.similarPhotoGroups.flatMap { $0.photos }
        XCTAssertEqual(allPhotos.filter { model.isSimilarPhotoMarked($0) }.count, 2, "two marked photos in the group")
        XCTAssertEqual(model.similarPhotosToMove.map { PathMath.path(of: $0.path) }.sorted(), [
            "/Users/test/Pictures/IMG_1.heic", "/Users/test/Pictures/IMG_1.mov", "/Users/test/Pictures/IMG_2.heic"
        ])
        await model.moveSimilarPhotosToTrash()
        XCTAssertEqual(fixture.trash.calls.moved.map { $0.path }.sorted(), [
            "/Users/test/Pictures/IMG_1.heic", "/Users/test/Pictures/IMG_1.mov", "/Users/test/Pictures/IMG_2.heic"
        ])
        XCTAssertEqual(try fixture.history.operations().count, 1, "one History entry (REQ-PHO-04)")
        XCTAssertTrue(fixture.audit.recorded.contains { $0.type == .itemMovedToTrash })
    }

    func testNothingMovesUntilThePersonConfirms() async throws {
        let (model, fixture) = try makeModel()
        await model.findSimilarPhotos()
        model.requestMoveSimilarPhotosToTrash()
        XCTAssertNil(model.pendingConfirmation, "nothing is marked, so there is nothing to ask")

        let copy = try XCTUnwrap(model.similarPhotoGroups.first?.photos.last)
        model.toggleSimilarPhotoMark(copy)
        model.requestMoveSimilarPhotosToTrash()

        let question = try XCTUnwrap(model.pendingConfirmation)
        XCTAssertEqual(question.kind, .moveSimilarPhotosToTrash)
        XCTAssertEqual(fixture.trash.calls.moved, [], "asking moves nothing")

        model.confirm(question)
        for _ in 0..<10_000 where fixture.trash.calls.moved.isEmpty { await Task.yield() }
        XCTAssertEqual(fixture.trash.calls.moved.map(\.path), ["/Users/test/Pictures/IMG_2.heic"])
    }

    func testUnmarkingACopyKeepsIt() async throws {
        let (model, _) = try makeModel()
        await model.findSimilarPhotos()
        let copy = try XCTUnwrap(model.similarPhotoGroups.first?.photos.last)
        model.toggleSimilarPhotoMark(copy)
        XCTAssertEqual(model.similarPhotosToMoveCount, 1)

        model.toggleSimilarPhotoMark(copy)

        XCTAssertFalse(model.isSimilarPhotoMarked(copy))
        XCTAssertEqual(model.similarPhotosToMoveCount, 0)
    }

    func testPlaceholderPhotosAreNeverMarkable() async throws {
        let placeholder = SimilarPhoto(path: "/Users/test/Pictures/IMG_9.heic", size: 4096, width: 0, height: 0,
                                       hash: "", iCloudPlaceholder: true)
        let (model, _) = try makeModel()
        model.toggleSimilarPhotoMark(placeholder)
        XCTAssertFalse(model.isSimilarPhotoMarked(placeholder))
    }
}
