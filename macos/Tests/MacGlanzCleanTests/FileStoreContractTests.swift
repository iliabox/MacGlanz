// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzSystem
import TestingUtilities
import XCTest

/// SPEC-024 REQ-SOL-03: what every `FileStore` promises about `shred`, asked of the real store and
/// of the fake, so a test that passes on the fake cannot hide what the real one refuses.
final class FileStoreContractTests: XCTestCase {
    /// One store with the same five things in it.
    private struct Subject {
        let store: any FileStore
        let folder: URL
        var file: URL { folder.appending(path: "file") }
        var link: URL { folder.appending(path: "link") }
        var hardLinked: URL { folder.appending(path: "hard") }
        var sparse: URL { folder.appending(path: "sparse") }
        var missing: URL { folder.appending(path: "missing") }
    }

    private var temporary: URL?

    override func tearDownWithError() throws {
        if let temporary { try FileManager.default.removeItem(at: temporary) }
    }

    private func realSubject() throws -> Subject {
        let folder = URL.temporaryDirectory.resolvingSymlinksInPath()
            .appending(component: "contract-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        temporary = folder
        let subject = Subject(store: FileManagerFileStore(), folder: folder)
        try Data("secret".utf8).write(to: subject.file)
        try FileManager.default.createSymbolicLink(at: subject.link, withDestinationURL: subject.file)
        let other = folder.appending(path: "other")
        try Data("shared".utf8).write(to: other)
        try FileManager.default.linkItem(at: other, to: subject.hardLinked)
        FileManager.default.createFile(atPath: subject.sparse.path(percentEncoded: false), contents: nil)
        let handle = try FileHandle(forWritingTo: subject.sparse)
        try handle.truncate(atOffset: 64 * 1_048_576)
        try handle.close()
        return subject
    }

    private func fakeSubject() -> Subject {
        let store = MockFileStore()
        let subject = Subject(store: store, folder: URL(filePath: "/contract", directoryHint: .isDirectory))
        store.addFileData("/contract/file", Data("secret".utf8))
        store.addSymbolicLink("/contract/link")
        store.addHardLinkedFile("/contract/hard", size: 6)
        store.addSparseFile("/contract/sparse", size: 64 * 1_048_576)
        return subject
    }

    private func assertContract(_ subject: Subject, _ name: String) throws {
        let store = subject.store
        let refusals: [(URL, MacGlanzError)] = [
            (subject.link, .notRegularFile(subject.link)),
            (subject.hardLinked, .hardLinked(subject.hardLinked)),
            (subject.sparse, .sparseFile(subject.sparse)),
            (subject.missing, .notFound(subject.missing))
        ]
        for (url, expected) in refusals {
            XCTAssertThrowsError(try store.shred(at: url, passes: 1, isAllowed: { _ in true }), name) { error in
                XCTAssertEqual(error as? MacGlanzError, expected, name)
            }
        }
        XCTAssertThrowsError(try store.shred(at: subject.file, passes: 1, isAllowed: { _ in false }), name) { error in
            XCTAssertEqual(error as? MacGlanzError, .protectedPath(subject.file), name)
        }
        for url in [subject.file, subject.hardLinked, subject.sparse] {
            XCTAssertTrue(store.exists(url), "\(name): a refusal keeps \(url.lastPathComponent)")
        }

        try store.shred(at: subject.file, passes: 1, isAllowed: { _ in true })

        XCTAssertFalse(store.exists(subject.file), name)
    }

    func testTheRealStoreKeepsTheContract() throws {
        try assertContract(try realSubject(), "real")
    }

    func testTheFakeStoreKeepsTheContract() throws {
        try assertContract(fakeSubject(), "fake")
    }
}
