// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-007 REQ-APP-04 through the UI model (owner decision 8A): leftovers of removed apps are a
/// separate list with nothing checked; checked ones go to the Trash, confirmed, with Undo.
@MainActor
final class OrphansTests: XCTestCase {
    private static func leftover(_ path: String, _ size: Int64) -> Leftover {
        Leftover(path: URL(filePath: path), size: size)
    }

    private static let editorCaches = leftover("/Users/test/Library/Caches/com.gone.Editor", 100)
    private static let editorPrefs = leftover("/Users/test/Library/Preferences/com.gone.Editor.plist", 5)
    private static let game = leftover("/Users/test/Library/Containers/com.gone.Game", 40)
    private static let orphans = [
        Orphan(bundleID: "com.gone.Editor", leftovers: [editorCaches, editorPrefs]),
        Orphan(bundleID: "com.gone.Game", leftovers: [game])
    ]

    private func found(dryRun: Bool = false) async throws -> (AppModel, JunkFixture) {
        let fixture = JunkFixture(
            items: [Self.editorCaches, Self.editorPrefs, Self.game].map {
                ScanItem(path: $0.path, size: $0.size, category: .appLeftovers)
            },
            preferences: InMemoryPreferencesStore(dryRun: dryRun), orphanFinder: StubOrphanFinder(Self.orphans)
        )
        let model = try fixture.makeModel()
        await model.applications.findOrphans()
        return (model, fixture)
    }

    private func moved(_ fixture: JunkFixture) -> [String] {
        fixture.trash.calls.moved.map { PathMath.path(of: $0) }.sorted()
    }

    func testNothingIsSearchedUntilAsked() throws {
        let fixture = JunkFixture(orphanFinder: StubOrphanFinder(Self.orphans))
        let model = try fixture.makeModel()
        XCTAssertEqual(model.applications.orphanPhase, .idle)
        XCTAssertEqual(fixture.orphanFinder.calls, 0)
    }

    func testFoundLeftoversStartUnchecked() async throws {
        let (model, _) = try await found()

        XCTAssertEqual(model.applications.orphanPhase, .ready)
        XCTAssertEqual(model.applications.orphans.map(\.id), ["com.gone.Editor", "com.gone.Game"])
        XCTAssertFalse(model.applications.isOrphanLeftoverChecked(Self.editorCaches))
        XCTAssertEqual(model.applications.orphansToMoveSize, 0)
        model.applications.requestMoveOrphansToTrash()
        XCTAssertNil(model.pendingConfirmation, "nothing checked, nothing asked")
    }

    func testCheckingOneOrAWholeApp() async throws {
        let (model, _) = try await found()

        model.applications.toggleOrphan(Self.orphans[0])
        XCTAssertTrue(model.applications.isOrphanChecked(Self.orphans[0]))
        XCTAssertEqual(model.applications.orphansToMoveSize, 105)
        model.applications.toggleOrphanLeftover(Self.editorPrefs)
        XCTAssertFalse(model.applications.isOrphanChecked(Self.orphans[0]))
        XCTAssertEqual(model.applications.orphansToMoveSize, 100)
        model.applications.toggleOrphan(Self.orphans[0])
        XCTAssertEqual(model.applications.orphansToMoveSize, 105, "a partly checked app becomes fully checked")
        model.applications.toggleOrphan(Self.orphans[0])
        XCTAssertEqual(model.applications.orphansToMoveSize, 0)
    }

    func testMovingAsksFirstThenMovesOnlyTheCheckedOnes() async throws {
        let (model, fixture) = try await found()
        model.applications.toggleOrphanLeftover(Self.editorCaches)
        model.applications.toggleOrphan(Self.orphans[1])

        model.applications.requestMoveOrphansToTrash()
        XCTAssertEqual(model.pendingConfirmation?.kind, .moveOrphansToTrash)
        XCTAssertEqual(moved(fixture), [])
        await model.applications.moveOrphansToTrash()

        XCTAssertEqual(moved(fixture), [PathMath.path(of: Self.game.path), PathMath.path(of: Self.editorCaches.path)].sorted())
        XCTAssertEqual(model.applications.orphans.map(\.id), ["com.gone.Editor"])
        XCTAssertEqual(model.applications.orphans.first?.leftovers, [Self.editorPrefs])
        XCTAssertEqual(model.applications.orphansToMoveSize, 0)
    }

    func testUndoPutsThemBackAndSearchesAgain() async throws {
        let (model, fixture) = try await found()
        model.applications.toggleOrphan(Self.orphans[1])
        await model.applications.moveOrphansToTrash()

        await model.undoLastClean()

        XCTAssertEqual(fixture.trash.calls.restored.count, 1)
        XCTAssertEqual(fixture.orphanFinder.calls, 2)
        XCTAssertEqual(model.applications.orphans.count, 2)
    }

    func testInDryRunModeItOnlyChecks() async throws {
        let (model, fixture) = try await found(dryRun: true)
        model.applications.toggleOrphan(Self.orphans[1])

        model.applications.requestMoveOrphansToTrash()
        XCTAssertNil(model.pendingConfirmation)
        await model.applications.moveOrphansToTrash()

        XCTAssertEqual(moved(fixture), [])
        XCTAssertEqual(model.applications.orphans.count, 2)
    }
}
