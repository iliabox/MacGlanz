// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import MacGlanzSystem
import XCTest

/// SPEC-022 REQ-SEC-05: the Shredder works through one descriptor. Real files, in a temporary folder only.
final class ShredOnDiskTests: XCTestCase {
    private var folder = URL(filePath: "/")
    private let store = FileManagerFileStore()

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func make(_ name: String, bytes: Int, fill: UInt8 = 0x41) throws -> URL {
        let url = folder.appending(component: name)
        try Data(repeating: fill, count: bytes).write(to: url)
        return url
    }

    private func shred(_ url: URL) throws {
        try Shredder(store: store, homeDirectory: URL(filePath: "/Users/nobody")).shred(url)
    }

    func testAlert14_RefusesHardLink() throws {
        let original = try make("original", bytes: 100)
        let second = folder.appending(component: "second")
        try FileManager.default.linkItem(at: original, to: second)

        XCTAssertThrowsError(try shred(original)) { error in
            XCTAssertEqual(error as? MacGlanzError, .hardLinked(original))
        }

        XCTAssertEqual(try Data(contentsOf: original), Data(repeating: 0x41, count: 100))
        XCTAssertEqual(try Data(contentsOf: second), Data(repeating: 0x41, count: 100))
    }

    func testAlert8_SymlinkIsNotFollowed() throws {
        let target = try make("target", bytes: 100)
        let link = folder.appending(component: "link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        XCTAssertThrowsError(try store.shred(at: link, passes: 1, isAllowed: { _ in true })) { error in
            XCTAssertEqual(error as? MacGlanzError, .notRegularFile(link))
        }

        XCTAssertEqual(try Data(contentsOf: target), Data(repeating: 0x41, count: 100))
    }

    /// A file whose length is not what its blocks suggest: the tail beyond the allocated size is
    /// overwritten too. The open reader still sees the file after its name is gone.
    func testAlert21_OverwritesLogicalLength() throws {
        let url = try make("tail", bytes: 2 << 20, fill: 0x41)
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(2 << 20) + 600_000)
        try handle.close()
        let reader = try FileHandle(forReadingFrom: url)
        defer { try? reader.close() }

        try shred(url)

        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
        let after = try XCTUnwrap(try reader.readToEnd())
        XCTAssertEqual(after.count, (2 << 20) + 600_000)
        XCTAssertFalse(after.prefix(4096).allSatisfy { $0 == 0x41 }, "the head is random")
        XCTAssertNotEqual(after.suffix(4096), Data(count: 4096), "the former hole is random too")
    }

    func testSparseFileIsRefused() throws {
        let url = try make("sparse", bytes: 1)
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: 100 << 20)
        try handle.close()

        XCTAssertThrowsError(try shred(url)) { error in
            XCTAssertEqual(error as? MacGlanzError, .sparseFile(url))
        }

        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
    }

    func testProtectedRealPathIsRefused() throws {
        let url = try make("kept", bytes: 100)

        XCTAssertThrowsError(try store.shred(at: url, passes: 1, isAllowed: { _ in false })) { error in
            XCTAssertEqual(error as? MacGlanzError, .protectedPath(url))
        }

        XCTAssertEqual(try Data(contentsOf: url), Data(repeating: 0x41, count: 100))
    }

    func testAPlainFileIsOverwrittenAndRemoved() throws {
        let url = try make("plain", bytes: 5_000)
        let reader = try FileHandle(forReadingFrom: url)
        defer { try? reader.close() }

        try shred(url)

        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
        XCTAssertNotEqual(try reader.readToEnd(), Data(repeating: 0x41, count: 5_000))
    }

    func testMissingAndFolderAreRefusedWithTheirOwnErrors() throws {
        let missing = folder.appending(component: "gone")
        XCTAssertThrowsError(try store.shred(at: missing, passes: 1, isAllowed: { _ in true })) { error in
            XCTAssertEqual(error as? MacGlanzError, .notFound(missing))
        }
        let sub = folder.appending(component: "dir", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        XCTAssertThrowsError(try store.shred(at: sub, passes: 1, isAllowed: { _ in true }))
    }
}
