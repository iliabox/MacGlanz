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
        XCTAssertTrue(ignoreStore.isUnreadable)
    }

    func testAChangeByAnotherProcessCountsAndIsNotOverwritten() throws {
        let store = MockFileStore()
        let clock = MockClock()
        let server = FileIgnoreListStore(fileURL: fileURL, store: store, clock: clock)
        XCTAssertFalse(server.current.isIgnored(path: keep))

        try FileIgnoreListStore(fileURL: fileURL, store: store).add(path: keep)
        clock.advance(by: 1)
        XCTAssertTrue(server.current.isIgnored(path: keep), "the app ignored it while the server runs")

        let other = URL(filePath: "/Users/test/Movies/other.mov")
        let another = URL(filePath: "/Users/test/Movies/another.mov")
        try FileIgnoreListStore(fileURL: fileURL, store: store).add(path: other)
        try server.add(path: another)
        let saved = FileIgnoreListStore(fileURL: fileURL, store: store).current
        XCTAssertTrue([keep, other, another].allSatisfy(saved.isIgnored(path:)), "nobody's change is lost")
    }

    func testDamageIsNoticedKeepsTheLastGoodListAndEndsWithTheFile() throws {
        let store = MockFileStore()
        let clock = MockClock()
        let ignoreStore = FileIgnoreListStore(fileURL: fileURL, store: store, clock: clock)
        try ignoreStore.add(path: keep)
        XCTAssertFalse(ignoreStore.isUnreadable)

        try store.write(Data("{".utf8), to: fileURL)
        clock.advance(by: 1)
        XCTAssertTrue(ignoreStore.isUnreadable)
        XCTAssertTrue(ignoreStore.current.isIgnored(path: keep), "the last good list still hides what it names")

        try store.removeItem(at: fileURL)
        clock.advance(by: 1)
        XCTAssertFalse(ignoreStore.isUnreadable, "deleting the damaged file is a way out")
        XCTAssertEqual(ignoreStore.current, IgnoreList())
    }

    func testTheAdminsPathsDoNotHideADamagedList() throws {
        let store = MockFileStore()
        try store.write(Data("not json".utf8), to: fileURL)
        let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

        let ignore = FileIgnoreListStore.withManagedPaths(
            ManagedConfig(ignorePaths: ["~/Work"]), fileURL: fileURL, store: store, homeDirectory: home
        )

        XCTAssertTrue(ignore.isUnreadable)
    }
}
