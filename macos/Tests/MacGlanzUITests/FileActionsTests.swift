// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// The Large Files context menu (SPEC-005 REQ-STO-01 file actions, SPEC-001 REQ-SAF-03):
/// Reveal in Finder and Quick Look only show files; Add to Ignore List only stops showing
/// and cleaning them. None of them moves or deletes anything.
@MainActor
final class FileActionsTests: XCTestCase {
    private let movie = ScanItem(
        path: URL(filePath: "/Users/test/Movies/Holiday.mov"), size: 2_000_000_000, category: .largeOldFiles
    )

    private func scannedModel(_ fixture: JunkFixture) async throws -> AppModel {
        let model = try fixture.makeModel()
        await model.smartScan.scan()
        return model
    }

    func testRevealAndQuickLookShowTheFilesAndChangeNothing() async throws {
        let fixture = JunkFixture(items: [movie])
        let model = try await scannedModel(fixture)
        let ids = Set(model.largeFiles.files.map(\.id))

        model.largeFiles.revealFiles(ids)
        model.largeFiles.quickLookFiles(ids)

        XCTAssertEqual(fixture.filePresenter.revealed, [[movie.path]])
        XCTAssertEqual(fixture.filePresenter.previewed, [[movie.path]])
        XCTAssertTrue(fixture.trash.calls.moved.isEmpty)
    }

    func testIgnoringAFileHidesItAndKeepsItWhereItIs() async throws {
        let fixture = JunkFixture(items: [movie])
        let model = try await scannedModel(fixture)
        model.largeFiles.fileSelection = Set(model.largeFiles.files.map(\.id))

        model.largeFiles.ignoreFiles(Set(model.largeFiles.files.map(\.id)))

        XCTAssertTrue(model.largeFiles.files.isEmpty)
        XCTAssertTrue(model.largeFiles.fileSelection.isEmpty)
        XCTAssertEqual(fixture.ignoreStore.current.paths, ["/Users/test/Movies/Holiday.mov"])
        XCTAssertEqual(model.settings.ignoredPaths, ["~/Movies/Holiday.mov"])
        XCTAssertTrue(fixture.trash.calls.moved.isEmpty, "ignoring never moves anything")
    }

    func testAnIgnoredPathCanBeShownAgain() async throws {
        let fixture = JunkFixture(items: [movie])
        let model = try await scannedModel(fixture)
        model.largeFiles.ignoreFiles(Set(model.largeFiles.files.map(\.id)))

        model.settings.stopIgnoring("/Users/test/Movies/Holiday.mov")

        XCTAssertTrue(fixture.ignoreStore.current.paths.isEmpty)
        XCTAssertTrue(model.settings.ignoredPaths.isEmpty)
    }

    func testAnIgnoreListThatCannotBeSavedIsAWarning() async throws {
        let fixture = JunkFixture(items: [movie], ignoreStore: InMemoryIgnoreListStore(failsToSave: true))
        let model = try await scannedModel(fixture)

        model.largeFiles.ignoreFiles(Set(model.largeFiles.files.map(\.id)))

        XCTAssertEqual(model.largeFiles.files.count, 1, "nothing changes when the list was not saved")
        XCTAssertEqual(model.scanWarnings.count, 1)
    }
}
