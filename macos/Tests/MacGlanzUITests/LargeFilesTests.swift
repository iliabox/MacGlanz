// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-005 REQ-STO-02 through the UI model: Smart Scan fills Large Files with real results,
/// and selected files go to the Trash only after confirmation, with Undo and a History entry.
@MainActor
final class LargeFilesTests: XCTestCase {
    private static let day: TimeInterval = 86_400
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private static func large(_ path: String, _ size: Int64, daysOld: Double) -> ScanItem {
        ScanItem(path: URL(filePath: path), size: size, category: .largeOldFiles, modifiedAt: now - daysOld * day)
    }

    private let movie = large("/Users/test/Movies/Holiday.mov", 2_000_000_000, daysOld: 10)
    private let archive = large("/Users/test/Documents/Old/backup.zip", 20_000_000, daysOld: 800)

    private func fixture() -> JunkFixture {
        JunkFixture(items: JunkFixture.defaultItems + [movie, archive], now: Self.now)
    }

    func testScanFillsLargeFilesAndKeepsThemOutOfSystemJunk() async throws {
        let model = try fixture().makeModel()
        XCTAssertTrue(model.largeFiles.files.isEmpty, "no sample data in the real app")

        await model.smartScan.scan()

        XCTAssertEqual(model.largeFiles.files.map(\.name).sorted(), ["Holiday.mov", "backup.zip"])
        XCTAssertEqual(model.largeFiles.totalFilesSize, 2_020_000_000)
        XCTAssertFalse(model.cleanup.junkItems.contains { $0.category == .largeOldFiles })
        XCTAssertEqual(model.cleanup.totalJunkSize, 4_500, "large files never count as junk")
    }

    func testAFileShowsItsFolderKindAndAge() async throws {
        let model = try fixture().makeModel()
        await model.smartScan.scan()

        let backup = try XCTUnwrap(model.largeFiles.files.first { $0.name == "backup.zip" })
        let holiday = try XCTUnwrap(model.largeFiles.files.first { $0.name == "Holiday.mov" })

        XCTAssertEqual(backup.location, "~/Documents/Old")
        XCTAssertEqual(backup.modifiedAt, Self.now - 800 * Self.day)
        XCTAssertTrue(backup.isOld)
        XCTAssertEqual(backup.symbol, "doc.zipper")
        XCTAssertFalse(holiday.isOld)
        XCTAssertEqual(holiday.symbol, "film")
        XCTAssertFalse(holiday.kind.isEmpty)
    }

    func testMovingFilesAsksFirstThenUsesTheTrashAndHistory() async throws {
        let fixture = fixture()
        let model = try fixture.makeModel()
        await model.smartScan.scan()
        model.largeFiles.fileSelection = [try XCTUnwrap(model.largeFiles.files.first { $0.name == "Holiday.mov" }).id]

        model.largeFiles.requestMoveFilesToTrash()
        XCTAssertEqual(model.pendingConfirmation?.kind, .moveFilesToTrash)
        XCTAssertTrue(fixture.trash.calls.moved.isEmpty, "asking moves nothing")

        await model.largeFiles.moveSelectedFilesToTrash()

        XCTAssertEqual(fixture.trash.calls.moved.map(\.lastPathComponent), ["Holiday.mov"])
        XCTAssertEqual(model.largeFiles.files.map(\.name), ["backup.zip"])
        XCTAssertTrue(model.largeFiles.fileSelection.isEmpty)
        XCTAssertEqual(model.pastCleans.history.first?.freedBytes, 2_000_000_000)
        guard case .finished = model.cleanPhase else { return XCTFail("expected a result with Undo") }
    }

    func testUndoPutsMovedFilesBack() async throws {
        let fixture = fixture()
        let model = try fixture.makeModel()
        await model.smartScan.scan()
        model.largeFiles.fileSelection = Set(model.largeFiles.files.map(\.id))
        await model.largeFiles.moveSelectedFilesToTrash()

        await model.undoLastClean()

        XCTAssertEqual(fixture.trash.calls.restored.count, 2)
        XCTAssertEqual(model.largeFiles.files.count, 2, "the scan after Undo finds them again")
    }

    func testANewScanClearsTheFileSelection() async throws {
        let model = try fixture().makeModel()
        await model.smartScan.scan()
        model.largeFiles.fileSelection = Set(model.largeFiles.files.map(\.id))

        await model.smartScan.scan()

        XCTAssertTrue(model.largeFiles.fileSelection.isEmpty)
    }
}
