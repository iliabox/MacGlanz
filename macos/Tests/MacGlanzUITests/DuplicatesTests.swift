// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-006 through the UI model (a separate Find Duplicates button; exactly one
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

    /// SPEC-006 REQ-DUP-07: a clone adds nothing to what the marked copies are said to free.
    func testMarkedCopiesAreCountedByWhatTheyFree() async throws {
        let paths = ["/Users/test/a", "/Users/test/b", "/Users/test/c"].map(Self.url)
        let group = DuplicateGroup(
            hash: "c", size: 1_000, original: paths[0], copies: [paths[1], paths[2]], sharing: [paths[1]: 0]
        )
        let model = try JunkFixture(duplicateFinder: StubDuplicateFinder(DuplicateResult(groups: [group], warnings: [])))
            .makeModel()
        await model.duplicates.findDuplicates()

        model.duplicates.selectAllDuplicatesExceptKeepers()

        XCTAssertEqual(model.duplicates.duplicatesToMoveCount, 2)
        XCTAssertEqual(model.duplicates.duplicatesToMoveSize, 1_000)
        model.duplicates.itemsRemoved([paths[2]])
        XCTAssertEqual(model.duplicates.duplicateGroups.first?.reclaimableBytes, 0)
    }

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
        await model.duplicates.findDuplicates()
        return (model, fixture)
    }

    private func moved(_ fixture: JunkFixture) -> [String] {
        fixture.trash.calls.moved.map { PathMath.path(of: $0) }.sorted()
    }

    /// The screen reads what is marked several times on every redraw, and a search can find
    /// thousands of groups: the list is worked out once until a mark or a kept copy changes.
    func testWhatIsMarkedIsWorkedOutOnceUntilItChanges() async throws {
        let groups = (0..<2_000).map { index in
            DuplicateGroup(
                hash: "\(index)", size: 10, original: Self.url("/Users/test/a/\(index)"),
                copies: [Self.url("/Users/test/b/\(index)")]
            )
        }
        let model = try JunkFixture(duplicateFinder: StubDuplicateFinder(DuplicateResult(groups: groups, warnings: [])))
            .makeModel()
        await model.duplicates.findDuplicates()
        model.duplicates.selectAllDuplicatesExceptKeepers()
        let clock = ContinuousClock()

        let first = clock.measure { _ = model.duplicates.duplicatesToMoveCount }
        let again = clock.measure { for _ in 0..<3 { _ = model.duplicates.duplicatesToMoveSize } }

        XCTAssertLessThan(again, first)
        model.duplicates.toggleDuplicate(Self.url("/Users/test/b/0"), in: groups[0])
        XCTAssertEqual(model.duplicates.duplicatesToMoveCount, 1_999)
        model.duplicates.keepDuplicate(Self.url("/Users/test/b/1"), in: groups[1])
        XCTAssertEqual(model.duplicates.duplicatesToMoveCount, 1_998)
    }

    func testNothingIsSearchedUntilAsked() throws {
        let fixture = fixture()
        let model = try fixture.makeModel()
        XCTAssertEqual(model.duplicates.duplicatePhase, .idle)
        XCTAssertEqual(fixture.duplicateFinder.calls, 0)
        XCTAssertEqual(model.duplicates.duplicateGroups, [])
    }

    func testFindingShowsTheGroupsAndMarksNothingByDefault() async throws {
        let (model, fixture) = try await found()

        XCTAssertEqual(fixture.duplicateFinder.calls, 1)
        XCTAssertEqual(model.duplicates.duplicatePhase, .ready)
        XCTAssertEqual(model.duplicates.duplicateGroups.map(\.id), ["v", "p"])
        XCTAssertEqual(model.duplicates.duplicateWarnings, ["w"])
        XCTAssertEqual(model.duplicates.duplicateKeeper(of: Self.photos), Self.photos.original)
        XCTAssertFalse(model.duplicates.isDuplicateMarked(Self.photos.original, in: Self.photos))
        XCTAssertFalse(model.duplicates.isDuplicateMarked(Self.photos.copies[0], in: Self.photos))
        XCTAssertFalse(model.duplicates.isDuplicateMarked(Self.video.copies[0], in: Self.video))
        XCTAssertEqual(model.duplicates.duplicatesToMoveCount, 0)
        XCTAssertEqual(model.duplicates.duplicatesToMoveSize, 0)
    }

    func testEveryCopyButAKeeperCanBeMarked() async throws {
        let (model, _) = try await found()

        XCTAssertEqual(model.duplicates.markableDuplicatesCount, Self.video.copies.count + Self.photos.copies.count)
    }

    func testAHomePathIsShownWithATilde() async throws {
        let (model, _) = try await found()

        XCTAssertEqual(model.paths.displayPath(Self.photos.original), "~/a/photo.jpg")
    }

    func testAnotherCopyCanBeKeptInstead() async throws {
        let (model, _) = try await found()

        model.duplicates.keepDuplicate(Self.photos.copies[1], in: Self.photos)

        XCTAssertEqual(model.duplicates.duplicateKeeper(of: Self.photos), Self.photos.copies[1])
        XCTAssertFalse(model.duplicates.isDuplicateMarked(Self.photos.original, in: Self.photos))
        XCTAssertFalse(model.duplicates.isDuplicateMarked(Self.photos.copies[1], in: Self.photos))
    }

    func testTheKeptCopyCanNeverBeMarked() async throws {
        let (model, _) = try await found()

        model.duplicates.toggleDuplicate(Self.photos.original, in: Self.photos)
        model.duplicates.toggleDuplicate(Self.photos.copies[0], in: Self.photos)

        XCTAssertFalse(model.duplicates.isDuplicateMarked(Self.photos.original, in: Self.photos))
        XCTAssertTrue(model.duplicates.isDuplicateMarked(Self.photos.copies[0], in: Self.photos))
        XCTAssertEqual(model.duplicates.duplicatesToMoveSize, 1_000)
    }

    func testSelectAllMarksEveryCopyExceptTheKeeper() async throws {
        let (model, _) = try await found()

        model.duplicates.selectAllDuplicatesExceptKeepers()

        XCTAssertTrue(model.duplicates.isDuplicateMarked(Self.photos.copies[0], in: Self.photos))
        XCTAssertTrue(model.duplicates.isDuplicateMarked(Self.photos.copies[1], in: Self.photos))
        XCTAssertTrue(model.duplicates.isDuplicateMarked(Self.video.copies[0], in: Self.video))
        XCTAssertFalse(model.duplicates.isDuplicateMarked(Self.photos.original, in: Self.photos))
        XCTAssertFalse(model.duplicates.isDuplicateMarked(Self.video.original, in: Self.video))
        XCTAssertEqual(model.duplicates.duplicatesToMoveCount, 3)
        XCTAssertEqual(model.duplicates.duplicatesToMoveSize, 2_000 + 5_000)
    }

    func testSelectAllRespectsACustomKeeper() async throws {
        let (model, _) = try await found()
        model.duplicates.keepDuplicate(Self.photos.copies[1], in: Self.photos)

        model.duplicates.selectAllDuplicatesExceptKeepers()

        XCTAssertTrue(model.duplicates.isDuplicateMarked(Self.photos.original, in: Self.photos))
        XCTAssertFalse(model.duplicates.isDuplicateMarked(Self.photos.copies[1], in: Self.photos))
        XCTAssertEqual(model.duplicates.duplicatesToMoveCount, 3)
    }

    func testDeselectAllClearsEveryMark() async throws {
        let (model, _) = try await found()
        model.duplicates.selectAllDuplicatesExceptKeepers()

        model.duplicates.deselectAllDuplicates()

        XCTAssertEqual(model.duplicates.duplicatesToMoveCount, 0)
        XCTAssertEqual(model.duplicates.duplicatesToMoveSize, 0)
    }

    func testMovingAsksFirstThenMovesEveryMarkedCopyButNeverAKeeper() async throws {
        let (model, fixture) = try await found()
        model.duplicates.keepDuplicate(Self.video.copies[0], in: Self.video)
        model.duplicates.selectAllDuplicatesExceptKeepers()

        model.duplicates.requestMoveDuplicatesToTrash()
        XCTAssertEqual(model.pendingConfirmation?.kind, .moveDuplicatesToTrash)
        XCTAssertEqual(moved(fixture), [], "asking moves nothing")
        await model.duplicates.moveDuplicatesToTrash()

        XCTAssertEqual(moved(fixture), ["/Users/test/a/clip.mov", "/Users/test/b/photo.jpg", "/Users/test/c/photo.jpg"])
        XCTAssertEqual(try fixture.history.operations().count, 1)
        XCTAssertEqual(model.duplicates.duplicateGroups, [], "a group with one file left is no longer a group")
        guard case .finished = model.cleanPhase else { return XCTFail("expected the result banner with Undo") }
    }

    func testAGroupWithCopiesLeftStays() async throws {
        let (model, _) = try await found()
        model.duplicates.selectAllDuplicatesExceptKeepers()
        model.duplicates.toggleDuplicate(Self.photos.copies[1], in: Self.photos)

        await model.duplicates.moveDuplicatesToTrash()

        XCTAssertEqual(model.duplicates.duplicateGroups.map(\.id), ["p"])
        XCTAssertEqual(model.duplicates.duplicateGroups.first?.copies, [Self.photos.copies[1]])
        XCTAssertEqual(model.duplicates.duplicatesToMoveSize, 0, "what was left unmarked stays unmarked")
    }

    func testNothingMarkedNothingAsked() async throws {
        let (model, _) = try await found()
        model.duplicates.requestMoveDuplicatesToTrash()
        XCTAssertNil(model.pendingConfirmation, "a fresh search marks nothing")
        model.duplicates.selectAllDuplicatesExceptKeepers()
        model.duplicates.deselectAllDuplicates()
        model.duplicates.requestMoveDuplicatesToTrash()
        XCTAssertNil(model.pendingConfirmation)
    }

    func testUndoPutsThemBackAndSearchesAgain() async throws {
        let (model, fixture) = try await found()
        model.duplicates.selectAllDuplicatesExceptKeepers()
        await model.duplicates.moveDuplicatesToTrash()

        await model.undoLastClean()

        XCTAssertEqual(fixture.trash.calls.restored.count, 3)
        XCTAssertEqual(fixture.duplicateFinder.calls, 2)
        XCTAssertEqual(model.duplicates.duplicateGroups.count, 2)
    }

    func testInDryRunModeItOnlyChecks() async throws {
        let (model, fixture) = try await found(dryRun: true)
        model.duplicates.selectAllDuplicatesExceptKeepers()

        model.duplicates.requestMoveDuplicatesToTrash()
        XCTAssertNil(model.pendingConfirmation)
        await model.duplicates.moveDuplicatesToTrash()

        XCTAssertEqual(moved(fixture), [])
        XCTAssertEqual(model.duplicates.duplicateGroups.count, 2)
    }

    func testRevealAndQuickLook() async throws {
        let (model, fixture) = try await found()
        model.duplicates.revealDuplicate(Self.photos.original)
        model.duplicates.quickLookDuplicate(Self.photos.original)
        XCTAssertEqual(fixture.filePresenter.revealed, [[Self.photos.original]])
        XCTAssertEqual(fixture.filePresenter.previewed, [[Self.photos.original]])
    }
}
