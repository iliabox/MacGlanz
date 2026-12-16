// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import TestingUtilities
import XCTest

/// SPEC-004 REQ-JNK-05: the Trash size is read only, never changed.
final class UserTrashInspectorTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    private func inspector(_ fileSystem: MockFileStore) -> UserTrashInspector {
        UserTrashInspector(fileSystem: fileSystem, index: DiskIndex(fileSystem: fileSystem), homeDirectory: home)
    }

    func testSumsEverythingInTheUsersTrash() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/.Trash/a.zip", size: 100)
        fileSystem.addFile("/Users/test/.Trash/Folder/b", size: 50)
        fileSystem.addFile("/Users/test/Documents/c", size: 1_000)

        XCTAssertEqual(inspector(fileSystem).trashSize(), 150)
    }

    func testAMissingTrashIsEmpty() {
        XCTAssertEqual(inspector(MockFileStore()).trashSize(), 0)
    }

    func testAnUnreadableTrashHasNoKnownSize() {
        let fileSystem = MockFileStore()
        fileSystem.addUnreadableDirectory("/Users/test/.Trash")

        XCTAssertNil(inspector(fileSystem).trashSize(), "without Full Disk Access the size is unknown, not zero")
    }

    func testContainsAnswersWhetherTheItemIsInTheTrash() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/.Trash/a.zip", size: 100)
        fileSystem.addDirectory("/Users/test/.Trash/Folder")
        fileSystem.addFile("/Users/test/Documents/c", size: 1_000)

        let inspector = inspector(fileSystem)
        XCTAssertTrue(inspector.contains(URL(filePath: "/Users/test/.Trash/a.zip")))
        XCTAssertTrue(inspector.contains(URL(filePath: "/Users/test/.Trash/Folder")))
        XCTAssertFalse(inspector.contains(URL(filePath: "/Users/test/.Trash/missing")))
    }
}
