// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

@testable import MacGlanzUI

/// SPEC-023 REQ-MAS-05/07: the welcome screen, adding and removing a chosen folder.
@MainActor
final class FolderGrantsModelTests: XCTestCase {
    struct PathBookmarks: BookmarkResolving {
        func makeBookmark(for url: URL) throws -> Data { Data(url.path.utf8) }
        func resolve(_ bookmark: Data) throws -> (url: URL, isStale: Bool) {
            (URL(fileURLWithPath: String(bytes: bookmark, encoding: .utf8) ?? ""), false)
        }
        func startAccessing(_ url: URL) -> Bool { true }
        func stopAccessing(_ url: URL) {}
    }

    private func model(withGrants: Bool = true) throws -> AppModel {
        var fixture = JunkFixture()
        if withGrants {
            let file = FileManager.default.temporaryDirectory.appending(path: "g-\(UUID()).json")
            addTeardownBlock { try? FileManager.default.removeItem(at: file) }
            fixture.folderGrants = FolderGrantStore(fileURL: file, resolver: PathBookmarks())
        }
        return try fixture.makeModel()
    }

    func testTheRegularEditionNeverAsksForAFolder() throws {
        let model = try model(withGrants: false)

        XCTAssertFalse(model.needsFolderChoice)
        model.addFolder(URL(filePath: "/tmp", directoryHint: .isDirectory))
        XCTAssertTrue(model.folderRows.isEmpty)
        model.removeFolder(UUID())
        model.refreshFolders()
    }

    func testTheWelcomeShowsUntilAFolderIsChosen() throws {
        let model = try model()
        XCTAssertTrue(model.needsFolderChoice)

        model.addFolder(FileManager.default.temporaryDirectory)

        XCTAssertFalse(model.needsFolderChoice)
        XCTAssertEqual(model.folderRows.count, 1)
        XCTAssertFalse(model.folderRows[0].needsAttention)
    }

    func testRefreshReadsTheBookmarksAgain() throws {
        let model = try model()
        model.addFolder(FileManager.default.temporaryDirectory)
        let before = model.folderRows

        model.refreshFolders()

        XCTAssertEqual(model.folderRows, before)
    }

    func testRemovingTheFolderBringsTheWelcomeBack() throws {
        let model = try model()
        model.addFolder(FileManager.default.temporaryDirectory)

        model.removeFolder(model.folderRows[0].id)

        XCTAssertTrue(model.needsFolderChoice)
        XCTAssertTrue(model.largeFileItems.isEmpty)
    }

    func testTheSpaceMapOffersOnlyTheChosenFolders() throws {
        let model = try model()
        XCTAssertTrue(model.storageMap.spaceMapTargets.isEmpty)

        model.addFolder(FileManager.default.temporaryDirectory)

        XCTAssertEqual(model.storageMap.spaceMapTargets.map(\.symbol), ["folder"])
    }
}

extension FolderGrantsModelTests {
    func testDuplicatesAndPhotosLookOnlyInTheChosenFolders() throws {
        var fixture = JunkFixture()
        let file = FileManager.default.temporaryDirectory.appending(path: "g-\(UUID()).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        fixture.folderGrants = FolderGrantStore(fileURL: file, resolver: PathBookmarks())
        let model = try fixture.makeModel()
        XCTAssertTrue(model.chosenFolders.isEmpty)

        model.addFolder(FileManager.default.temporaryDirectory)

        XCTAssertEqual(model.chosenFolders.count, 1)
    }
}
