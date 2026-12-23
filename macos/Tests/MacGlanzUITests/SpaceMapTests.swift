// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-005 REQ-STO-01/04/05 through the UI model (owner decisions: the map starts at the home
/// folder with a disk menu; a box offers Quick Look, Reveal, Ignore and Move to Trash with
/// confirmation and Undo; protected boxes can never be moved).
@MainActor
final class SpaceMapTests: XCTestCase {
    private static func file(_ path: String, _ size: Int64, protected: Bool = false) -> SpaceNode {
        SpaceNode(path: URL(filePath: path), size: size, kind: .file, isProtected: protected)
    }

    private static func folder(_ path: String, _ children: [SpaceNode], protected: Bool = false) -> SpaceNode {
        SpaceNode(
            path: URL(filePath: path, directoryHint: .isDirectory), size: children.reduce(0) { $0 + $1.size },
            kind: .directory, isProtected: protected, children: children
        )
    }

    private static let movie = file("/Users/test/Movies/Holiday.mov", 800)
    private static let movies = folder("/Users/test/Movies", [movie])
    private static let deep = SpaceNode(
        path: URL(filePath: "/Users/test/Projects", directoryHint: .isDirectory), size: 300, kind: .directory,
        isProtected: false
    )
    private static let keychains = file("/Users/test/Library/Keychains/login.keychain-db", 50, protected: true)
    private static let homeMap = SpaceMap(
        root: folder("/Users/test", [movies, deep, keychains], protected: true), warnings: []
    )
    private static let projectsMap = SpaceMap(
        root: folder("/Users/test/Projects", [file("/Users/test/Projects/build.zip", 300)]), warnings: ["one warning"]
    )
    private static let external = StorageVolume(url: URL(filePath: "/Volumes/Backup"), name: "Backup", isStartup: false)
    private static let startup = StorageVolume(url: URL(filePath: "/"), name: "Macintosh HD", isStartup: true)

    private func fixture(dryRun: Bool = false) -> (JunkFixture, StubSpaceMapBuilder) {
        let builder = StubSpaceMapBuilder([Self.homeMap, Self.projectsMap])
        let fixture = JunkFixture(
            items: [ScanItem(path: Self.movie.path, size: 800, category: .largeOldFiles)],
            preferences: InMemoryPreferencesStore(dryRun: dryRun),
            spaceMapBuilder: builder, volumes: StubVolumes([Self.startup, Self.external])
        )
        return (fixture, builder)
    }

    /// A model whose home map is built, with the fixture (and its map builder) behind it.
    private struct Built {
        let model: AppModel
        let fixture: JunkFixture
        var builder: StubSpaceMapBuilder { fixture.spaceMapBuilder }
    }

    private func builtModel(dryRun: Bool = false) async throws -> Built {
        let fixture = fixture(dryRun: dryRun).0
        let model = try fixture.makeModel()
        await model.storageMap.buildSpaceMap()
        return Built(model: model, fixture: fixture)
    }

    func testStartsAtHomeWithEveryDiskInTheMenu() throws {
        let model = try fixture().0.makeModel()
        XCTAssertEqual(model.storageMap.spaceMapTargets.map(\.url.path), ["/Users/test", "/", "/Volumes/Backup"])
        XCTAssertEqual(model.storageMap.spaceMapTargets.map(\.title).dropFirst(), ["Macintosh HD", "Backup"])
        XCTAssertEqual(model.storageMap.selectedSpaceMapTarget?.url.path, "/Users/test")
        XCTAssertEqual(model.storageMap.spaceMapPhase, .idle)
        XCTAssertNil(model.storageMap.currentSpaceNode)
    }

    func testBuildingShowsTheHomeFolderAndItsBoxes() async throws {
        let built = try await builtModel()
        let (model, builder) = (built.model, built.builder)

        XCTAssertEqual(builder.roots, ["/Users/test"])
        XCTAssertEqual(model.storageMap.spaceMapPhase, .ready)
        XCTAssertEqual(model.storageMap.currentSpaceNode?.id, "/Users/test")
        let tiles = model.storageMap.spaceTiles(in: CGRect(x: 0, y: 0, width: 300, height: 200))
        XCTAssertEqual(tiles.map(\.id), [Self.movies.id, Self.deep.id, Self.keychains.id])
    }

    func testAnotherDiskStartsAgainFromThatDisk() async throws {
        let built = try await builtModel()
        let (model, builder) = (built.model, built.builder)

        model.storageMap.selectSpaceMapTarget(Self.external.id)
        XCTAssertEqual(model.storageMap.spaceMapPhase, .idle)
        await model.storageMap.buildSpaceMap()

        XCTAssertEqual(builder.roots, ["/Users/test", "/Volumes/Backup"])
    }

    func testOpeningAFolderAndGoingBackWithThePathBar() async throws {
        let model = try await builtModel().model

        await model.storageMap.openSpaceNode(Self.movies)

        XCTAssertEqual(model.storageMap.currentSpaceNode?.id, Self.movies.id)
        XCTAssertEqual(model.storageMap.spaceMapCrumbs.map(\.name), ["test", "Movies"])
        model.storageMap.showSpaceCrumb(0)
        XCTAssertEqual(model.storageMap.currentSpaceNode?.id, "/Users/test")
    }

    func testADeepFolderIsBuiltWhenOpened() async throws {
        let built = try await builtModel()
        let (model, builder) = (built.model, built.builder)

        await model.storageMap.openSpaceNode(Self.deep)

        XCTAssertEqual(builder.roots.last, "/Users/test/Projects")
        XCTAssertEqual(model.storageMap.currentSpaceNode?.children.map(\.name), ["build.zip"])
        XCTAssertEqual(model.storageMap.spaceMapWarnings, ["one warning"])
    }

    func testFilesCannotBeOpened() async throws {
        let model = try await builtModel().model
        await model.storageMap.openSpaceNode(Self.movie)
        XCTAssertEqual(model.storageMap.currentSpaceNode?.id, "/Users/test")
    }

    func testRevealAndQuickLookOnlyShowTheItem() async throws {
        let built = try await builtModel()
        let (model, fixture) = (built.model, built.fixture)
        model.storageMap.revealSpaceNode(Self.movies)
        model.storageMap.quickLookSpaceNode(Self.movies)
        XCTAssertEqual(fixture.filePresenter.revealed, [[Self.movies.path]])
        XCTAssertEqual(fixture.filePresenter.previewed, [[Self.movies.path]])
    }

    func testIgnoringTakesTheBoxOffTheMap() async throws {
        let built = try await builtModel()
        let (model, fixture) = (built.model, built.fixture)

        model.storageMap.ignoreSpaceNode(Self.movies)

        XCTAssertTrue(fixture.ignoreStore.current.isIgnored(path: Self.movies.path))
        XCTAssertEqual(model.storageMap.currentSpaceNode?.children.map(\.name), ["Projects", "login.keychain-db"])
        XCTAssertEqual(model.storageMap.currentSpaceNode?.size, 350)
        XCTAssertEqual(model.settings.ignoredPaths, ["~/Movies"])
    }

    func testMovingToTheTrashAsksFirstThenUsesTheCleaner() async throws {
        let built = try await builtModel()
        let (model, fixture) = (built.model, built.fixture)
        XCTAssertTrue(model.storageMap.canMoveSpaceNodeToTrash(Self.movie))

        model.storageMap.requestMoveSpaceNodeToTrash(Self.movie)
        XCTAssertEqual(model.pendingConfirmation?.kind, .moveSpaceItemToTrash(path: Self.movie.id))
        XCTAssertTrue(fixture.trash.calls.moved.isEmpty, "asking moves nothing")
        await model.storageMap.moveSpaceItemToTrash(path: Self.movie.id)

        XCTAssertEqual(fixture.trash.calls.moved, [Self.movie.path])
        XCTAssertEqual(try fixture.history.operations().count, 1)
        XCTAssertEqual(model.storageMap.currentSpaceNode?.size, 350, "the box leaves the map")
        guard case .finished = model.cleanPhase else { return XCTFail("expected the result banner with Undo") }
    }

    func testUndoPutsItBackAndBuildsTheMapAgain() async throws {
        let built = try await builtModel()
        let (model, fixture, builder) = (built.model, built.fixture, built.builder)
        await model.storageMap.moveSpaceItemToTrash(path: Self.movie.id)

        await model.undoLastClean()

        XCTAssertEqual(fixture.trash.calls.restored, [Self.movie.path])
        XCTAssertEqual(builder.roots.last, "/Users/test")
        XCTAssertEqual(model.storageMap.currentSpaceNode?.size, 1150)
    }

    func testProtectedBoxesAndFoldedBoxesCanNeverBeMoved() async throws {
        let built = try await builtModel()
        let (model, fixture) = (built.model, built.fixture)
        let others = SpaceNode(
            path: URL(filePath: "/Users/test/\(SpaceNode.othersName)"), size: 5, kind: .others(count: 3), isProtected: true
        )

        XCTAssertFalse(model.storageMap.canMoveSpaceNodeToTrash(Self.keychains))
        XCTAssertFalse(model.storageMap.canMoveSpaceNodeToTrash(others))
        model.storageMap.requestMoveSpaceNodeToTrash(Self.keychains)
        XCTAssertNil(model.pendingConfirmation)
        await model.storageMap.moveSpaceItemToTrash(path: Self.keychains.id)
        XCTAssertEqual(fixture.trash.calls.moved, [])
    }

    func testInDryRunModeTheMapOnlyChecks() async throws {
        let built = try await builtModel(dryRun: true)
        let (model, fixture) = (built.model, built.fixture)

        model.storageMap.requestMoveSpaceNodeToTrash(Self.movie)
        XCTAssertNil(model.pendingConfirmation)
        await model.storageMap.moveSpaceItemToTrash(path: Self.movie.id)

        XCTAssertEqual(fixture.trash.calls.moved, [])
        XCTAssertEqual(model.storageMap.currentSpaceNode?.size, 1150)
    }
}
