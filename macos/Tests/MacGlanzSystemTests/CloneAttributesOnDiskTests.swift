// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Darwin
import MacGlanzCore
import MacGlanzSystem
import XCTest

/// SPEC-006 REQ-DUP-07 against the APFS of the temporary folder.
final class CloneAttributesOnDiskTests: XCTestCase {
    private var root = URL(filePath: "/")
    private let fileSystem = FileManagerFileSystem()
    private let length = 1_048_576

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appending(component: "macglanz-clones-\(UUID().uuidString)", directoryHint: .isDirectory)
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func file(_ name: String) throws -> URL {
        let url = root.appending(component: name)
        try Data((0..<length).map { _ in UInt8.random(in: .min ... .max) }).write(to: url)
        return url
    }

    private func clone(_ source: URL, _ name: String) throws -> URL {
        let url = root.appending(component: name)
        XCTAssertEqual(clonefile(source.path(percentEncoded: false), url.path(percentEncoded: false), 0), 0)
        return url
    }

    func testAPlainFileFreesItsWholeSize() throws {
        let plain = try file("plain")

        XCTAssertNil(fileSystem.freeableLimit(of: plain))
    }

    func testClonesFreeNothing() throws {
        let original = try file("original")
        let copy = try clone(original, "copy")

        XCTAssertEqual(fileSystem.freeableLimit(of: original), 0)
        XCTAssertEqual(fileSystem.freeableLimit(of: copy), 0)
    }

    func testAChangedCloneFreesOnlyWhatItWrote() throws {
        let original = try file("original")
        let copy = try clone(original, "copy")
        let handle = try FileHandle(forWritingTo: copy)
        try handle.write(contentsOf: Data("changed".utf8))
        try handle.synchronize()
        try handle.close()

        let limit = try XCTUnwrap(fileSystem.freeableLimit(of: copy))
        XCTAssertGreaterThan(limit, 0)
        XCTAssertLessThan(limit, Int64(length))
    }

    /// Moving one of two names of a file frees nothing, wherever the other name is.
    func testAFileWithAnotherNameFreesNothing() throws {
        let original = try file("original")
        try FileManager.default.linkItem(at: original, to: root.appending(component: "link"))

        XCTAssertEqual(fileSystem.freeableLimit(of: original), 0)
    }

    func testAMissingFileFreesNothing() {
        let missing = root.appending(component: "missing")

        XCTAssertEqual(fileSystem.freeableLimit(of: missing), 0)
    }

    func testTheFileStoreAnswersAsTheFileSystemDoes() throws {
        let original = try file("original")
        let copy = try clone(original, "copy")
        let store = FileManagerFileStore()

        XCTAssertEqual(store.freeableLimit(of: copy), 0)
    }
}
