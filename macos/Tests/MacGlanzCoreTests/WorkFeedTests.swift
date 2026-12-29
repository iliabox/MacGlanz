// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzSystem
import XCTest

/// What the screens show while something long runs: the folder read last.
final class WorkFeedTests: XCTestCase {
    func testTheFeedKeepsOnlyTheLastPath() {
        let feed = WorkFeed()
        XCTAssertNil(feed.current)

        feed.note(URL(filePath: "/a"))
        feed.note(URL(filePath: "/b"))

        XCTAssertEqual(feed.current, "/b")
    }

    func testTheFileSystemNotesTheFolderItLists() throws {
        let folder = FileManager.default.temporaryDirectory.appending(component: "macglanz-feed-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let feed = WorkFeed()

        _ = try FileManagerFileSystem(feed: feed).contentsOfDirectory(at: folder)

        XCTAssertEqual(feed.current, folder.path(percentEncoded: false))
    }
}
