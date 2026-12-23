// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-024 SOL-T04: what one screen moves to the Trash leaves the other screens' lists, and Undo
/// searches again where the person had already searched.
@MainActor
final class CrossFeatureCleanTests: XCTestCase {
    private static let shared = URL(filePath: "/Users/test/Movies/shared.mov")
    private static let other = URL(filePath: "/Users/test/Movies/copy.mov")
    private static let third = URL(filePath: "/Users/test/Movies/third.mov")

    private func loaded() async throws -> (AppModel, JunkFixture) {
        let fixture = JunkFixture(
            items: [ScanItem(path: Self.shared, size: 900, category: .largeOldFiles)],
            duplicateFinder: StubDuplicateFinder(DuplicateResult(
                groups: [DuplicateGroup(hash: "d", size: 900, original: Self.other, copies: [Self.shared, Self.third])],
                warnings: []
            )),
            orphanFinder: StubOrphanFinder([
                Orphan(bundleID: "com.gone.Player", leftovers: [Leftover(path: Self.shared, size: 900)])
            ])
        )
        let model = try fixture.makeModel()
        await model.scan()
        await model.duplicates.findDuplicates()
        await model.applications.findOrphans()
        return (model, fixture)
    }

    private func moveSharedFile(_ model: AppModel) async throws {
        model.largeFiles.fileSelection = [try XCTUnwrap(model.largeFiles.files.first?.id)]
        await model.largeFiles.moveSelectedFilesToTrash()
    }

    func testCleanRemovesMovedPathsFromEveryList() async throws {
        let (model, _) = try await loaded()

        try await moveSharedFile(model)

        XCTAssertEqual(model.largeFiles.files, [])
        XCTAssertEqual(model.duplicates.duplicateGroups.first?.copies, [Self.third])
        XCTAssertEqual(model.applications.orphans, [])
    }

    func testUndoSearchesAgainWhereThePersonSearched() async throws {
        let (model, fixture) = try await loaded()
        try await moveSharedFile(model)

        await model.undoLastClean()

        XCTAssertEqual(fixture.duplicateFinder.calls, 2)
        XCTAssertEqual(fixture.orphanFinder.calls, 2)
        XCTAssertEqual(model.duplicates.duplicateGroups.first?.copies, [Self.shared, Self.third])
        XCTAssertEqual(model.applications.orphans.count, 1)
    }
}
