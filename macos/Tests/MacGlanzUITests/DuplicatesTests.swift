// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-006 through the UI model (owner decisions: a separate Find Duplicates button; exactly one
/// copy is always kept, the first by default, another can be chosen; nothing is marked after a
/// search — the person marks copies by hand or with Select All / Deselect All; marked copies go
/// to the Trash through the Cleaner, confirmed, with History and Undo).
@MainActor
final class DuplicatesTests: XCTestCase {
    private static func url(_ path: String) -> URL { URL(filePath: path) }

    private static let photos = DuplicateGroup(
        hash: "p", size: 1_000, original: url("/Users/test/a/photo.jpg"),
        copies: [url("/Users/test/b/photo.jpg"), url("/Users/test/c/photo.jpg")]
    )
    private static let video = DuplicateGroup(
        hash: "v", size: 5_000, original: url("/Users/test/a/clip.mov"), copies: [url("/Users/test/z/clip.mov")]
    )

    private func fixture(dryRun: Bool = false) -> JunkFixture {
        let paths = [Self.photos, Self.video].flatMap { [$0.original] + $0.copies }
        return JunkFixture(
            items: paths.map { ScanItem(path: $0, size: 10, category: .duplicates) },
            preferences: InMemoryPreferencesStore(dryRun: dryRun),
            duplicateFinder: StubDuplicateFinder(DuplicateResult(groups: [Self.video, Self.photos], warnings: ["w"]))
        )
    }

    private func found(dryRun: Bool = false) async throws -> (AppModel, JunkFixture) {
        let fixture = fixture(dryRun: dryRun)
        let model = try fixture.makeModel()
        await model.findDuplicates()
        return (model, fixture)
    }

    private func moved(_ fixture: JunkFixture) -> [String] {
        fixture.trash.calls.moved.map { PathMath.path(of: $0) }.sorted()
    }

    func testNothingIsSearchedUntilAsked() throws {
        let fixture = fixture()
        let model = try fixture.makeModel()
        XCTAssertEqual(model.duplicatePhase, .idle)
        XCTAssertEqual(fixture.duplicateFinder.calls, 0)
        XCTAssertEqual(model.duplicateGroups, [])
    }

    func testFindingShowsTheGroupsAndMarksNothingByDefault() async throws {
        let (model, fixture) = try await found()

        XCTAssertEqual(fixture.duplicateFinder.calls, 1)
        XCTAssertEqual(model.duplicatePhase, .ready)
        XCTAssertEqual(model.duplicateGroups.map(\.id), ["v", "p"])
        XCTAssertEqual(model.duplicateWarnings, ["w"])
        XCTAssertEqual(model.duplicateKeeper(of: Self.photos), Self.photos.original)
        XCTAssertFalse(model.isDuplicateMarked(Self.photos.original, in: Self.photos))
        XCTAssertFalse(model.isDuplicateMarked(Self.photos.copies[0], in: Self.photos))
        XCTAssertFalse(model.isDuplicateMarked(Self.video.copies[0], in: Self.video))
        XCTAssertEqual(model.duplicatesToMoveCount, 0)
        XCTAssertEqual(model.duplicatesToMoveSize, 0)
    }

    func testEveryCopyButAKeeperCanBeMarked() async throws {
        let (model, _) = try await found()

        XCTAssertEqual(model.markableDuplicatesCount, Self.video.copies.count + Self.photos.copies.count)
    }

    func testAHomePathIsShownWithATilde() async throws {
        let (model, _) = try await found()

        XCTAssertEqual(model.displayPath(Self.photos.original), "~/a/photo.jpg")
    }

    func testAnotherCopyCanBeKeptInstead() async throws {
        let (model, _) = try await found()

        model.keepDuplicate(Self.photos.copies[1], in: Self.photos)

        XCTAssertEqual(model.duplicateKeeper(of: Self.photos), Self.photos.copies[1])
        XCTAssertFalse(model.isDuplicateMarked(Self.photos.original, in: Self.photos))
        XCTAssertFalse(model.isDuplicateMarked(Self.photos.copies[1], in: Self.photos))
    }

    func testTheKeptCopyCanNeverBeMarked() async throws {
        let (model, _) = try await found()

        model.toggleDuplicate(Self.photos.original, in: Self.photos)
        model.toggleDuplicate(Self.photos.copies[0], in: Self.photos)

        XCTAssertFalse(model.isDuplicateMarked(Self.photos.original, in: Self.photos))
        XCTAssertTrue(model.isDuplicateMarked(Self.photos.copies[0], in: Self.photos))
        XCTAssertEqual(model.duplicatesToMoveSize, 1_000)
    }

    func testSelectAllMarksEveryCopyExceptTheKeeper() async throws {
        let (model, _) = try await found()

        model.selectAllDuplicatesExceptKeepers()

        XCTAssertTrue(model.isDuplicateMarked(Self.photos.copies[0], in: Self.photos))
        XCTAssertTrue(model.isDuplicateMarked(Self.photos.copies[1], in: Self.photos))
        XCTAssertTrue(model.isDuplicateMarked(Self.video.copies[0], in: Self.video))
        XCTAssertFalse(model.isDuplicateMarked(Self.photos.original, in: Self.photos))
        XCTAssertFalse(model.isDuplicateMarked(Self.video.original, in: Self.video))
        XCTAssertEqual(model.duplicatesToMoveCount, 3)
        XCTAssertEqual(model.duplicatesToMoveSize, 2_000 + 5_000)
    }

    func testSelectAllRespectsACustomKeeper() async throws {
        let (model, _) = try await found()
        model.keepDuplicate(Self.photos.copies[1], in: Self.photos)

        model.selectAllDuplicatesExceptKeepers()

        XCTAssertTrue(model.isDuplicateMarked(Self.photos.original, in: Self.photos))
        XCTAssertFalse(model.isDuplicateMarked(Self.photos.copies[1], in: Self.photos))
        XCTAssertEqual(model.duplicatesToMoveCount, 3)
    }

    func testDeselectAllClearsEveryMark() async throws {
        let (model, _) = try await found()
        model.selectAllDuplicatesExceptKeepers()

        model.deselectAllDuplicates()

        XCTAssertEqual(model.duplicatesToMoveCount, 0)
        XCTAssertEqual(model.duplicatesToMoveSize, 0)
    }

    func testMovingAsksFirstThenMovesEveryMarkedCopyButNeverAKeeper() async throws {
        let (model, fixture) = try await found()
        model.keepDuplicate(Self.video.copies[0], in: Self.video)
        model.selectAllDuplicatesExceptKeepers()

        model.requestMoveDuplicatesToTrash()
        XCTAssertEqual(model.pendingConfirmation?.kind, .moveDuplicatesToTrash)
        XCTAssertEqual(moved(fixture), [], "asking moves nothing")
        await model.moveDuplicatesToTrash()

        XCTAssertEqual(moved(fixture), ["/Users/test/a/clip.mov", "/Users/test/b/photo.jpg", "/Users/test/c/photo.jpg"])
        XCTAssertEqual(try fixture.history.operations().count, 1)
        XCTAssertEqual(model.duplicateGroups, [], "a group with one file left is no longer a group")
        guard case .finished = model.cleanPhase else { return XCTFail("expected the result banner with Undo") }
    }

    func testAGroupWithCopiesLeftStays() async throws {
        let (model, _) = try await found()
        model.selectAllDuplicatesExceptKeepers()
        model.toggleDuplicate(Self.photos.copies[1], in: Self.photos)

        await model.moveDuplicatesToTrash()

        XCTAssertEqual(model.duplicateGroups.map(\.id), ["p"])
        XCTAssertEqual(model.duplicateGroups.first?.copies, [Self.photos.copies[1]])
        XCTAssertEqual(model.duplicatesToMoveSize, 0, "what was left unmarked stays unmarked")
    }

    func testNothingMarkedNothingAsked() async throws {
        let (model, _) = try await found()
        model.requestMoveDuplicatesToTrash()
        XCTAssertNil(model.pendingConfirmation, "a fresh search marks nothing")
        model.selectAllDuplicatesExceptKeepers()
        model.deselectAllDuplicates()
        model.requestMoveDuplicatesToTrash()
        XCTAssertNil(model.pendingConfirmation)
    }

    func testUndoPutsThemBackAndSearchesAgain() async throws {
        let (model, fixture) = try await found()
        model.selectAllDuplicatesExceptKeepers()
        await model.moveDuplicatesToTrash()

        await model.undoLastClean()

        XCTAssertEqual(fixture.trash.calls.restored.count, 3)
        XCTAssertEqual(fixture.duplicateFinder.calls, 2)
        XCTAssertEqual(model.duplicateGroups.count, 2)
    }

    func testInDryRunModeItOnlyChecks() async throws {
        let (model, fixture) = try await found(dryRun: true)
        model.selectAllDuplicatesExceptKeepers()

        model.requestMoveDuplicatesToTrash()
        XCTAssertNil(model.pendingConfirmation)
        await model.moveDuplicatesToTrash()

        XCTAssertEqual(moved(fixture), [])
        XCTAssertEqual(model.duplicateGroups.count, 2)
    }

    func testRevealAndQuickLook() async throws {
        let (model, fixture) = try await found()
        model.revealDuplicate(Self.photos.original)
        model.quickLookDuplicate(Self.photos.original)
        XCTAssertEqual(fixture.filePresenter.revealed, [[Self.photos.original]])
        XCTAssertEqual(fixture.filePresenter.previewed, [[Self.photos.original]])
    }
}
