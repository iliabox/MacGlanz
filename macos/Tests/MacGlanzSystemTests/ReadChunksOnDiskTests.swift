// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzSystem
import TestingUtilities
import XCTest

/// SPEC-006 REQ-DUP-01: a real file is read piece by piece, so a large one never fills the memory.
/// Works in a temporary folder only.
final class ReadChunksOnDiskTests: XCTestCase {
    private var folder = URL(filePath: "/")

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func chunks(_ name: String, size: Int) throws -> [Data] {
        var chunks: [Data] = []
        for system in [FileManagerFileSystem(), FileManagerFileStore()] as [any FileSystemProviding] {
            chunks = []
            try system.readChunks(of: folder.appending(component: name), size: size) { chunks.append($0) }
        }
        return chunks
    }

    func testTheContentComesInOrderInPiecesOfTheGivenSize() throws {
        try Data("abcdefgh".utf8).write(to: folder.appending(component: "file"))

        XCTAssertEqual(try chunks("file", size: 3), [Data("abc".utf8), Data("def".utf8), Data("gh".utf8)])
        XCTAssertEqual(try chunks("file", size: 8), [Data("abcdefgh".utf8)])
    }

    func testAnEmptyFileGivesNothing() throws {
        try Data().write(to: folder.appending(component: "empty"))
        XCTAssertEqual(try chunks("empty", size: 3), [])
    }

    func testAMissingFileIsNotFound() {
        XCTAssertThrowsError(try chunks("missing", size: 3)) { error in
            guard case MacGlanzError.notFound = error else { return XCTFail("expected notFound, got \(error)") }
        }
    }

    /// The caller's error stops the reading and arrives unchanged.
    func testAnErrorOfTheCallerStopsTheReading() throws {
        struct Stop: Error {}
        let file = folder.appending(component: "file")
        try Data("abcdef".utf8).write(to: file)
        var count = 0

        XCTAssertThrowsError(try FileManagerFileSystem().readChunks(of: file, size: 2) { _ in
            count += 1
            throw Stop()
        }) { XCTAssertTrue($0 is Stop) }
        XCTAssertEqual(count, 1)
    }

    func testIdentityIsStableAndNeverFollowsALink() throws {
        let file = folder.appending(component: "file")
        try Data(count: 4).write(to: file)
        let link = folder.appending(component: "link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)

        for system in [FileManagerFileSystem(), FileManagerFileStore()] as [any FileSystemProviding] {
            let first = try XCTUnwrap(try system.identity(of: file))
            XCTAssertEqual(try system.identity(of: file), first)
            XCTAssertNotEqual(try system.identity(of: link), first, "the link itself, not its target")
            XCTAssertThrowsError(try system.identity(of: folder.appending(component: "missing")))
        }
    }

    func testOnlyTheMacsOwnDiskIsReadSeveralFilesAtOnce() {
        let reader = FileManagerFileSystem()

        XCTAssertTrue(reader.readsSeveralAtOnce(under: FileManager.default.temporaryDirectory))
        XCTAssertFalse(reader.readsSeveralAtOnce(under: URL(filePath: "/does/not/exist")))
    }

    /// The reader that jumps to the end gives what reading the whole file gives.
    func testTheEndsOfAFileAreItsFirstAndLastBytes() throws {
        let url = FileManager.default.temporaryDirectory.appending(component: "macglanz-ends-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = MockFileStore()
        for length in [0, 3, 10, 25] {
            let content = Data((0..<length).map { UInt8($0) })
            try content.write(to: url)
            store.addFileData("/ends", content)

            let ends = try FileManagerFileSystem().readEnds(of: url, length: 10)

            XCTAssertEqual(ends, content.prefix(10) + content.suffix(10), "\(length)")
            XCTAssertEqual(try store.readEnds(of: URL(filePath: "/ends"), length: 10), ends, "\(length)")
        }
    }
}
