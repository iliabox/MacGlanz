// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// The buttons call the `start…` methods, which run the work in a task of their own.
@MainActor
final class StartActionsTests: XCTestCase {
    private static let log = ScanItem(
        path: JunkFixture.home.appending(path: "Library/Developer/Xcode/DerivedData/a.o"), size: 10, category: .systemJunk,
        ruleID: "xcode.derived-data"
    )

    private func eventually(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<500 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition(), file: file, line: line)
    }

    func testStartUndoingTheLastCleanPutsItBack() async throws {
        let model = try JunkFixture(items: [Self.log]).makeModel()
        await model.smartScan.scan()
        await model.cleanup.cleanSelectedJunk()

        model.session.startUndoingLastClean()

        try await eventually { model.cleanPhase == .undone(failures: 0) }
    }

    func testStartUndoFromHistoryPutsTheOperationBack() async throws {
        let model = try JunkFixture(items: [Self.log]).makeModel()
        await model.smartScan.scan()
        await model.cleanup.cleanSelectedJunk()
        let operation = try XCTUnwrap(model.pastCleans.history.first)

        model.pastCleans.startUndo(operation.id)

        try await eventually { model.pastCleans.history.first?.undoneAt != nil }
    }

    func testStartRefreshingHealthAndRunningMaintenanceFillTheScreen() async throws {
        let fixture = JunkFixture()
        let model = try fixture.makeModel()

        model.performance.startRefreshingHealth()
        model.performance.startMaintenance(.verifyDisk)

        try await eventually { model.performance.health != nil && fixture.maintenance.ran == [.verifyDisk] }
    }

    func testStartBuildingAndOpeningTheSpaceMap() async throws {
        let root = SpaceNode(path: JunkFixture.home, size: 5, kind: .directory, isProtected: false)
        let builder = StubSpaceMapBuilder([SpaceMap(root: root, warnings: [])])
        let model = try JunkFixture(spaceMapBuilder: builder).makeModel()

        model.storageMap.startBuildingSpaceMap()
        try await eventually { model.storageMap.spaceMapPhase == SpaceMapPhase.ready }

        model.storageMap.startOpeningSpaceNode(root)
        try await eventually { !builder.roots.isEmpty }
    }

    func testRevealingAPathAsksFinder() throws {
        let fixture = JunkFixture()
        let model = try fixture.makeModel()

        model.paths.revealPath(Self.log.path)

        XCTAssertEqual(fixture.filePresenter.revealed, [[Self.log.path]])
    }

    func testAHistoryThatCannotBeReadIsAWarningNotACrash() async throws {
        let model = try JunkFixture(history: UnreadableHistory()).makeModel()

        await model.pastCleans.loadHistory()

        XCTAssertEqual(model.scanWarnings, ["History could not be read."])
    }

    func testAnIgnoreListThatCannotBeSavedIsAWarning() throws {
        let model = try JunkFixture(ignoreStore: InMemoryIgnoreListStore(failsToSave: true)).makeModel()

        model.storageMap.ignoreSpaceNode(SpaceNode(path: Self.log.path, size: 1, kind: .file, isProtected: false))

        XCTAssertEqual(model.scanWarnings, ["The ignore list could not be saved."])
    }

    private struct UnreadableHistory: HistoryStore {
        func record(_ operation: CleanOperation) throws {}
        func operations() throws -> [CleanOperation] { throw CocoaError(.fileReadCorruptFile) }
        func operation(id: UUID) throws -> CleanOperation? { nil }
        func markUndone(id: UUID, at date: Date) throws {}
    }
}
