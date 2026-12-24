// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization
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

    /// Answers at once until `blocks` is set; then only when its task is cancelled.
    private final class SlowFinder: SimilarPhotoFinding {
        let result: SimilarPhotoResult
        let blocks = Mutex(false)
        init(_ result: SimilarPhotoResult) { self.result = result }
        func find(roots: [URL], minSize: Int64) async -> SimilarPhotoResult {
            guard blocks.withLock({ $0 }) else { return result }
            // A test that never stops the search ends on its own.
            try? await Task.sleep(for: .seconds(5))
            return SimilarPhotoResult()
        }
    }

    func testStoppingASearchKeepsWhatWasThere() async throws {
        let finder = SlowFinder(SimilarPhotoResult(groups: [group()]))
        let model = try JunkFixture(similarPhotoFinder: finder).makeModel()
        await model.similarPhotos.findSimilarPhotos()
        finder.blocks.withLock { $0 = true }

        model.similarPhotos.startFindingSimilarPhotos()
        let search = try XCTUnwrap(model.similarPhotos.searchTask)
        while !model.similarPhotos.isFindingSimilarPhotos { await Task.yield() }
        model.similarPhotos.stopFindingSimilarPhotos()
        await search.value

        XCTAssertFalse(model.similarPhotos.isFindingSimilarPhotos)
        XCTAssertEqual(model.similarPhotos.similarPhotoGroups, [group()])
    }

    func testNothingIsMarkedAfterAFind() async throws {
        let (model, _) = try makeModel()
        await model.similarPhotos.findSimilarPhotos()
        XCTAssertEqual(model.similarPhotos.similarPhotoGroups.count, 1)
        XCTAssertTrue(model.similarPhotos.similarPhotosToMove.isEmpty, "the person marks copies by hand (REQ-PHO-03)")
    }

    func testMarkedCopiesGoToTrashWithCompanionHistoryAndAudit() async throws {
        let (model, fixture) = try makeModel()
        await model.similarPhotos.findSimilarPhotos()
        let copy = try XCTUnwrap(model.similarPhotos.similarPhotoGroups.first?.photos.first)
        model.similarPhotos.toggleSimilarPhotoMark(copy)
        XCTAssertTrue(model.similarPhotos.isSimilarPhotoMarked(copy), "the mark must stick")
        let pair = ["/Users/test/Pictures/IMG_1.heic", "/Users/test/Pictures/IMG_1.mov"]
        XCTAssertEqual(model.similarPhotos.similarPhotosToMove.map { PathMath.path(of: $0.path) }.sorted(), pair)

        await model.similarPhotos.moveSimilarPhotosToTrash()

        XCTAssertEqual(fixture.trash.calls.moved.map { $0.path }.sorted(), pair)
        XCTAssertEqual(try fixture.history.operations().count, 1, "one History entry (REQ-PHO-04)")
        XCTAssertTrue(fixture.audit.recorded.contains { $0.type == .itemMovedToTrash })
        XCTAssertEqual(model.similarPhotos.similarPhotoGroups, [], "the one photo left is not a group")
        XCTAssertEqual(model.similarPhotos.similarPhotosToMoveCount, 0)
    }

    func testOnePhotoOfAGroupAlwaysStays() async throws {
        let (model, _) = try makeModel()
        await model.similarPhotos.findSimilarPhotos()
        let photos = try XCTUnwrap(model.similarPhotos.similarPhotoGroups.first?.photos)
        XCTAssertFalse(photos.contains { model.similarPhotos.isSimilarPhotoKept($0) }, "nothing is decided before the first mark")

        model.similarPhotos.toggleSimilarPhotoMark(photos[0])
        model.similarPhotos.toggleSimilarPhotoMark(photos[1])
        XCTAssertFalse(model.similarPhotos.isSimilarPhotoMarked(photos[1]))
        XCTAssertTrue(model.similarPhotos.isSimilarPhotoKept(photos[1]))

        // The person can still choose the other one.
        model.similarPhotos.toggleSimilarPhotoMark(photos[0])
        model.similarPhotos.toggleSimilarPhotoMark(photos[1])
        XCTAssertTrue(model.similarPhotos.isSimilarPhotoMarked(photos[1]))
        XCTAssertTrue(model.similarPhotos.isSimilarPhotoKept(photos[0]))
    }

    func testMovedPhotosLeaveTheirGroupAndTheRestStays() async throws {
        let photos = (1...3).map { photo("/Users/test/Pictures/P\($0).heic") }
        let fixture = JunkFixture(
            items: photos.map { JunkFixture.item($0.path, $0.size, "test.photos") },
            similarPhotoFinder: StubFinder(SimilarPhotoResult(groups: [SimilarPhotoGroup(hash: "abc", photos: photos)]))
        )
        let model = try fixture.makeModel()
        await model.similarPhotos.findSimilarPhotos()
        model.similarPhotos.toggleSimilarPhotoMark(photos[0])

        await model.similarPhotos.moveSimilarPhotosToTrash()

        XCTAssertEqual(model.similarPhotos.similarPhotoGroups.map(\.photos), [[photos[1], photos[2]]])
        XCTAssertFalse(model.similarPhotos.isSimilarPhotoMarked(photos[0]))
    }

    func testAMovieSharedWithTheKeptPhotoStays() async throws {
        let movie = "/Users/test/Pictures/IMG_1.mov"
        let photos = [photo("/Users/test/Pictures/IMG_1.heic", movie: movie), photo("/Users/test/Pictures/IMG_1.jpg", movie: movie)]
        let model = try JunkFixture(
            similarPhotoFinder: StubFinder(SimilarPhotoResult(groups: [SimilarPhotoGroup(hash: "abc", photos: photos)]))
        ).makeModel()
        await model.similarPhotos.findSimilarPhotos()

        model.similarPhotos.toggleSimilarPhotoMark(photos[1])

        XCTAssertEqual(model.similarPhotos.similarPhotosToMove.map { PathMath.path(of: $0.path) }, [photos[1].path])
    }

    private func photo(_ path: String, movie: String? = nil) -> SimilarPhoto {
        SimilarPhoto(path: path, size: 2_000_000, width: 4032, height: 3024, hash: "abc",
                     iCloudPlaceholder: false, livePhotoCompanion: movie)
    }

    func testNothingMovesUntilThePersonConfirms() async throws {
        let (model, fixture) = try makeModel()
        await model.similarPhotos.findSimilarPhotos()
        model.similarPhotos.requestMoveSimilarPhotosToTrash()
        XCTAssertNil(model.pendingConfirmation, "nothing is marked, so there is nothing to ask")

        let copy = try XCTUnwrap(model.similarPhotos.similarPhotoGroups.first?.photos.last)
        model.similarPhotos.toggleSimilarPhotoMark(copy)
        model.similarPhotos.requestMoveSimilarPhotosToTrash()

        let question = try XCTUnwrap(model.pendingConfirmation)
        XCTAssertEqual(question.kind, .moveSimilarPhotosToTrash)
        XCTAssertEqual(fixture.trash.calls.moved, [], "asking moves nothing")

        model.confirm(question)
        for _ in 0..<10_000 where fixture.trash.calls.moved.isEmpty { await Task.yield() }
        XCTAssertEqual(fixture.trash.calls.moved.map(\.path), ["/Users/test/Pictures/IMG_2.heic"])
    }

    func testUnmarkingACopyKeepsIt() async throws {
        let (model, _) = try makeModel()
        await model.similarPhotos.findSimilarPhotos()
        let copy = try XCTUnwrap(model.similarPhotos.similarPhotoGroups.first?.photos.last)
        model.similarPhotos.toggleSimilarPhotoMark(copy)
        XCTAssertEqual(model.similarPhotos.similarPhotosToMoveCount, 1)

        model.similarPhotos.toggleSimilarPhotoMark(copy)

        XCTAssertFalse(model.similarPhotos.isSimilarPhotoMarked(copy))
        XCTAssertEqual(model.similarPhotos.similarPhotosToMoveCount, 0)
    }

    func testPlaceholderPhotosAreNeverMarkable() async throws {
        let placeholder = SimilarPhoto(path: "/Users/test/Pictures/IMG_9.heic", size: 4096, width: 0, height: 0,
                                       hash: "", iCloudPlaceholder: true)
        let (model, _) = try makeModel()
        model.similarPhotos.toggleSimilarPhotoMark(placeholder)
        XCTAssertFalse(model.similarPhotos.isSimilarPhotoMarked(placeholder))
    }
}
