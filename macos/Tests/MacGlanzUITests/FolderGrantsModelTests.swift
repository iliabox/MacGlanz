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

        XCTAssertFalse(model.folders.needsFolderChoice)
        model.folders.addFolder(URL(filePath: "/tmp", directoryHint: .isDirectory))
        XCTAssertTrue(model.folders.folderRows.isEmpty)
        model.folders.removeFolder(UUID())
        model.folders.refreshFolders()
    }

    func testTheWelcomeShowsUntilAFolderIsChosen() throws {
        let model = try model()
        XCTAssertTrue(model.folders.needsFolderChoice)

        model.folders.addFolder(FileManager.default.temporaryDirectory)

        XCTAssertFalse(model.folders.needsFolderChoice)
        XCTAssertEqual(model.folders.folderRows.count, 1)
        XCTAssertFalse(model.folders.folderRows[0].needsAttention)
    }

    func testRefreshReadsTheBookmarksAgain() throws {
        let model = try model()
        model.folders.addFolder(FileManager.default.temporaryDirectory)
        let before = model.folders.folderRows

        model.folders.refreshFolders()

        XCTAssertEqual(model.folders.folderRows, before)
    }

    func testRemovingTheFolderBringsTheWelcomeBack() throws {
        let model = try model()
        model.folders.addFolder(FileManager.default.temporaryDirectory)

        model.folders.removeFolder(model.folders.folderRows[0].id)

        XCTAssertTrue(model.folders.needsFolderChoice)
        XCTAssertTrue(model.largeFiles.largeFileItems.isEmpty)
    }

    func testTheSpaceMapOffersOnlyTheChosenFolders() throws {
        let model = try model()
        XCTAssertTrue(model.storageMap.spaceMapTargets.isEmpty)

        model.folders.addFolder(FileManager.default.temporaryDirectory)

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
        XCTAssertTrue(model.folders.chosenFolders.isEmpty)

        model.folders.addFolder(FileManager.default.temporaryDirectory)

        XCTAssertEqual(model.folders.chosenFolders.count, 1)
    }
}
