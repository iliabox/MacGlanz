// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import TestingUtilities
import XCTest

/// REQ-SAF-03: the ignore list is kept in a JSON file in a mock store; ignoring never touches
/// the file itself.
final class FileIgnoreListStoreTests: XCTestCase {
    private let keep = URL(filePath: "/Users/test/Movies/keep.mov")
    private let fileURL = URL(filePath: "/store/ignore.json", directoryHint: .notDirectory)

    func testAMissingFileIsAnEmptyList() {
        let store = MockFileStore()
        XCTAssertEqual(FileIgnoreListStore(fileURL: fileURL, store: store).current, IgnoreList())
    }

    func testAddedPathsAreSavedAndReadBack() throws {
        let store = MockFileStore()

        try FileIgnoreListStore(fileURL: fileURL, store: store).add(path: keep)

        XCTAssertEqual(FileIgnoreListStore(fileURL: fileURL, store: store).current.paths, ["/Users/test/Movies/keep.mov"])
    }

    func testRemovedPathsAreGoneAfterReopening() throws {
        let store = MockFileStore()
        let ignoreStore = FileIgnoreListStore(fileURL: fileURL, store: store)
        try ignoreStore.add(path: keep)

        try ignoreStore.remove(path: "/Users/test/Movies/keep.mov")

        XCTAssertTrue(FileIgnoreListStore(fileURL: fileURL, store: store).current.paths.isEmpty)
    }

    func testTheAdminsPathsJoinThePersonsOwnAndAreNeverSaved() throws {
        let store = MockFileStore()
        let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)
        let managed = ManagedConfig(ignorePaths: ["~/Library/Caches/com.example"])
        let ignore = FileIgnoreListStore.withManagedPaths(managed, fileURL: fileURL, store: store, homeDirectory: home)

        try ignore.add(path: keep)

        XCTAssertTrue(ignore.current.isIgnored(path: keep))
        XCTAssertTrue(ignore.current.isIgnored(path: URL(filePath: "/Users/test/Library/Caches/com.example/blob")))
        XCTAssertEqual(FileIgnoreListStore(fileURL: fileURL, store: store).current.paths, ["/Users/test/Movies/keep.mov"])
        let unmanaged = FileIgnoreListStore.withManagedPaths(nil, fileURL: fileURL, store: store, homeDirectory: home)
        XCTAssertEqual(unmanaged.current.paths, ["/Users/test/Movies/keep.mov"])
    }

    /// A damaged file is never overwritten: the user's list may still be recovered from it.
    func testADamagedFileIsNeverOverwritten() throws {
        let store = MockFileStore()
        try store.write(Data("not json".utf8), to: fileURL)
        let ignoreStore = FileIgnoreListStore(fileURL: fileURL, store: store)

        XCTAssertThrowsError(try ignoreStore.add(path: keep))
        XCTAssertEqual(try store.data(contentsOf: fileURL), Data("not json".utf8))
    }
}
