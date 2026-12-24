// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzScan
import TestingUtilities
import XCTest

/// SPEC-013 §7: how old a log folder is, for the minimum age of automatic cleaning.
final class NewestChangeTests: XCTestCase {
    private static let old = Date(timeIntervalSince1970: 1_000)
    private static let new = Date(timeIntervalSince1970: 2_000)
    private let folder = URL(filePath: "/Users/test/Library/Logs/App", directoryHint: .isDirectory)

    func testAFolderIsAsNewAsItsNewestFile() {
        let store = MockFileStore()
        store.addFile("/Users/test/Library/Logs/App/old.log", size: 1, modifiedAt: Self.old)
        store.addFile("/Users/test/Library/Logs/App/deep/new.log", size: 1, modifiedAt: Self.new)

        XCTAssertEqual(DiskIndex(fileSystem: store).newestChange(of: folder), Self.new)
    }

    func testOneFileThatCannotTellMakesTheAgeUnknown() {
        let store = MockFileStore()
        store.addFile("/Users/test/Library/Logs/App/old.log", size: 1, modifiedAt: Self.old)
        store.addFile("/Users/test/Library/Logs/App/undated.log", size: 1)

        XCTAssertNil(DiskIndex(fileSystem: store).newestChange(of: folder))
    }

    func testAMissingItemHasNoAge() {
        XCTAssertNil(DiskIndex(fileSystem: MockFileStore()).newestChange(of: folder))
    }
}
