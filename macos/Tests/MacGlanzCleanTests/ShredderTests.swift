// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import TestingUtilities
import XCTest

/// REQ-SAF-06: the Shredder refuses protected paths and folders, and removes a normal file.
/// Everything runs on a mock store; no real file is touched.
final class ShredderTests: XCTestCase {
    private let home = URL(filePath: "/home", directoryHint: .isDirectory)

    func testRefusesProtectedPath() {
        let path = URL(filePath: "/System/Library/CoreServices/SystemVersion.plist")
        XCTAssertThrowsError(try Shredder(store: MockFileStore(), homeDirectory: home).shred(path)) { error in
            XCTAssertEqual(error as? MacGlanzError, .protectedPath(path))
        }
    }

    func testShredsNormalFile() throws {
        let store = MockFileStore()
        let file = URL(filePath: "/home/secret.bin")
        store.addFileData(PathMath.path(of: file), Data(repeating: 0x41, count: 3 * 1_048_576 + 5))
        try Shredder(store: store, homeDirectory: home).shred(file, passes: 2)
        XCTAssertFalse(store.exists(file))
        XCTAssertEqual(store.overwritten, [MockFileStore.OverwriteCall(url: file, size: 3 * 1_048_576 + 5, passes: 2)])
        XCTAssertEqual(store.removed, [file])
    }

    func testTheOnePassShredIsTheDefault() throws {
        let store = MockFileStore()
        let file = URL(filePath: "/home/note.txt")
        store.addFileData(PathMath.path(of: file), Data("s".utf8))

        try Shredder(store: store, homeDirectory: home).shred(file)

        XCTAssertEqual(store.overwritten.map(\.passes), [1], "one pass: more adds wear on SSDs, not safety")
        XCTAssertFalse(store.exists(file))
    }

    func testRefusesFoldersAndSymbolicLinks() {
        let store = MockFileStore()
        store.addDirectory("/home/folder")
        store.addFileData("/home/folder/target.bin", Data("x".utf8))
        store.addSymbolicLink("/home/link")
        let shredder = Shredder(store: store, homeDirectory: home)
        XCTAssertThrowsError(try shredder.shred(URL(filePath: "/home/folder"))) { error in
            XCTAssertEqual(error as? MacGlanzError, .notRegularFile(URL(filePath: "/home/folder")))
        }
        XCTAssertThrowsError(try shredder.shred(URL(filePath: "/home/link"))) { error in
            XCTAssertEqual(error as? MacGlanzError, .notRegularFile(URL(filePath: "/home/link")))
        }
        XCTAssertTrue(store.exists(URL(filePath: "/home/folder/target.bin")))
    }

    func testAMissingFileIsNotFound() {
        let store = MockFileStore()
        XCTAssertThrowsError(try Shredder(store: store, homeDirectory: home).shred(URL(filePath: "/home/gone"))) { error in
            XCTAssertEqual(error as? MacGlanzError, .notFound(URL(filePath: "/home/gone")))
        }
    }

    func testRefusesProtectedPathUnderAMagicPrefix() {
        for text in ["/.nofollow/home/.ssh/id", "/.resolve/1/home/Library/Keychains/login.keychain-db"] {
            let store = MockFileStore()
            store.addFileData(text, Data("x".utf8))
            let path = URL(filePath: text)

            XCTAssertThrowsError(try Shredder(store: store, homeDirectory: home).shred(path), text) { error in
                XCTAssertEqual(error as? MacGlanzError, .protectedPath(path))
            }
            XCTAssertEqual(store.removed, [])
        }
    }
}
