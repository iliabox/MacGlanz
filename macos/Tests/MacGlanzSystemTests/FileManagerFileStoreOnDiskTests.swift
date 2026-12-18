// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Darwin
import Foundation
import MacGlanzCore
import MacGlanzSystem
import XCTest

/// The real file store on disk (SPEC-001/022): every test works in its own temporary folder only.
final class FileManagerFileStoreOnDiskTests: XCTestCase {
    private var folder = URL(filePath: "/")
    private let store = FileManagerFileStore()

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    func testDirectoryContentsListWhatExistsAndAMissingFolderThrows() throws {
        try store.createDirectory(at: folder.appending(component: "a/b"))
        try store.write(Data("1".utf8), to: folder.appending(component: "one"))

        let names = try store.contentsOfDirectory(at: folder).map(\.lastPathComponent).sorted()

        XCTAssertEqual(names, ["a", "one"])
        XCTAssertThrowsError(try store.contentsOfDirectory(at: folder.appending(component: "missing")))
    }

    func testCreateFileIfMissingNeverOverwrites() throws {
        let file = folder.appending(component: "log.txt")
        try store.createFileIfMissing(at: file)
        try store.write(Data("kept".utf8), to: file)

        try store.createFileIfMissing(at: file)

        XCTAssertEqual(try store.data(contentsOf: file), Data("kept".utf8))
    }

    func testAppendCreatesTheParentFolderAndKeepsTheEarlierBytes() throws {
        let file = folder.appending(component: "deep/audit.log")

        try store.append(Data("a".utf8), to: file)
        try store.append(Data("b".utf8), to: file)

        XCTAssertEqual(try store.data(contentsOf: file), Data("ab".utf8))
    }

    func testRemoveAndMoveChangeTheDiskAsAsked() throws {
        let source = folder.appending(component: "from.txt")
        let destination = folder.appending(component: "to.txt")
        try store.write(Data("x".utf8), to: source)

        try store.moveItem(at: source, to: destination)

        XCTAssertFalse(store.exists(source))
        XCTAssertTrue(store.exists(destination))

        try store.removeItem(at: destination)

        XCTAssertFalse(store.exists(destination))
        XCTAssertThrowsError(try store.removeItem(at: destination), "removing a missing file is an error, not a silent success")
    }

    /// The safety rule: a file leaves its place only through the Trash, and the Trash URL is returned.
    func testTrashItemMovesTheFileToTheTrashAndReturnsItsNewURL() throws {
        let file = folder.appending(component: "to-trash.txt")
        try store.write(Data("x".utf8), to: file)

        let trashed = try store.trashItem(at: file)
        addTeardownBlock { try? FileManager.default.removeItem(at: trashed) }

        XCTAssertFalse(store.exists(file))
        XCTAssertTrue(store.exists(trashed))
        XCTAssertTrue(trashed.path(percentEncoded: false).contains("/.Trash/"))
    }

    func testExclusiveAccessCreatesTheFolderAndReturnsTheBodyResult() throws {
        let target = folder.appending(component: "new/sub/data.json")

        let value = try store.withExclusiveAccess(to: target) { 42 }

        XCTAssertEqual(value, 42)
        XCTAssertTrue(store.exists(target.deletingLastPathComponent()))
    }

    func testExclusiveAccessGivesUpWhenTheLockIsHeld() throws {
        let target = folder.appending(component: "locked/data.json")
        try store.createDirectory(at: target.deletingLastPathComponent())
        let descriptor = open(target.deletingLastPathComponent().path(percentEncoded: false), O_RDONLY)
        defer { close(descriptor) }
        XCTAssertEqual(flock(descriptor, LOCK_EX | LOCK_NB), 0)
        let shortWait = FileManagerFileStore(lockTimeout: 0.05)

        XCTAssertThrowsError(try shortWait.withExclusiveAccess(to: target) { "never" }) { error in
            XCTAssertEqual((error as? POSIXError)?.code, .EWOULDBLOCK)
        }
    }

    func testOverwriteKeepsTheSizeAndChangesTheBytes() throws {
        let file = folder.appending(component: "secret.bin")
        let original = Data(repeating: 0, count: 4_096)
        try store.write(original, to: file)

        try store.overwriteWithRandomData(at: file, size: 4_096, passes: 1)

        let after = try store.data(contentsOf: file)
        XCTAssertEqual(after.count, 4_096)
        XCTAssertNotEqual(after, original)
    }
}
