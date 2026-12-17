// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import MacGlanzSystem
import TestingUtilities
import XCTest

/// REQ-SAF-03 with a real file in a temporary folder: macOS caches file attributes, and the store
/// must still notice a change another process made.
final class IgnoreListOnDiskTests: XCTestCase {
    func testAChangeOnDiskIsNoticed() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "MacGlanzIgnore-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "ignore.json", directoryHint: .notDirectory)
        let clock = MockClock()
        let server = FileIgnoreListStore(fileURL: file, store: FileManagerFileStore(), clock: clock)
        let app = FileIgnoreListStore(fileURL: file, store: FileManagerFileStore())

        for name in ["a", "b", "c"] {
            let path = URL(filePath: "/Users/test/\(name)")
            XCTAssertFalse(server.current.isIgnored(path: path))
            try app.add(path: path)
            clock.advance(by: 1)
            XCTAssertTrue(server.current.isIgnored(path: path))
        }
    }
}
