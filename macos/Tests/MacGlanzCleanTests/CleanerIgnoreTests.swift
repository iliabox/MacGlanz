// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import TestingUtilities
import XCTest

/// REQ-SAF-03: a folder never goes to the Trash together with something the person ignores.
final class CleanerIgnoreTests: XCTestCase {
    func testAFolderWithAnIgnoredFileInsideStays() async {
        let store = MockFileStore()
        store.addFile("/Users/test/Library/Caches/app/keep.db", size: 10)
        store.addFile("/Users/test/Library/Caches/other/blob", size: 10)
        let trash = SpyTrashService()
        let cleaner = Cleaner.testing(
            trash: trash, history: InMemoryHistoryStore(), fileSystem: store,
            ignore: IgnoreList(paths: [URL(filePath: "/Users/test/Library/Caches/app/keep.db")]),
            homeDirectory: URL(filePath: "/Users/test", directoryHint: .isDirectory)
        )
        let items = ["app", "other"].map {
            ScanItem(path: URL(filePath: "/Users/test/Library/Caches/" + $0), size: 10, category: .systemJunk, ruleID: "test.rule")
        }

        for dryRun in [true, false] {
            var operation: CleanOperation?
            for await progress in cleaner.clean(items, confirmed: true, dryRun: dryRun, actor: .user) {
                if case let .finished(finished, _) = progress { operation = finished }
            }
            XCTAssertEqual(operation?.results.first?.skipReason, .ignored)
            XCTAssertEqual(operation?.results.last?.skipReason, dryRun ? .dryRun : nil)
        }
        XCTAssertEqual(trash.calls.moved.map { PathMath.path(of: $0) }, ["/Users/test/Library/Caches/other"])
    }

    func testAMagicPrefixDoesNotMoveWhatIsProtectedOrIgnored() async {
        let store = MockFileStore()
        let paths = ["/.nofollow/Users/test/Library/Keychains/login.keychain-db", "/.resolve/1/Users/test/Library/Caches/keep.db"]
        paths.forEach { store.addFile($0, size: 10) }
        let trash = SpyTrashService()
        let cleaner = Cleaner.testing(
            trash: trash, history: InMemoryHistoryStore(), fileSystem: store,
            ignore: IgnoreList(paths: [URL(filePath: "/Users/test/Library/Caches/keep.db")]),
            homeDirectory: URL(filePath: "/Users/test", directoryHint: .isDirectory)
        )
        let items = paths.map { ScanItem(path: URL(filePath: $0), size: 10, category: .systemJunk, ruleID: "test.rule") }

        var operation: CleanOperation?
        for await progress in cleaner.clean(items, confirmed: true, dryRun: false, actor: .user) {
            if case let .finished(finished, _) = progress { operation = finished }
        }

        XCTAssertEqual(operation?.results.map(\.skipReason), [.protectedPath, .ignored])
        XCTAssertEqual(trash.calls.moved, [])
    }
}
