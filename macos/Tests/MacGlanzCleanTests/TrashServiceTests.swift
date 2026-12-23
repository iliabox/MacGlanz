// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import TestingUtilities
import XCTest

/// The real Trash service refuses protected paths before touching anything. Its happy path
/// would put files into the user's real Trash, so it is not unit-tested; the restore math runs
/// on a mock store instead.
final class TrashServiceTests: XCTestCase {
    func testRefusesProtectedPaths() {
        let service = FileManagerTrashService(store: MockFileStore(), homeDirectory: URL(filePath: "/Users/test"))
        let path = URL(filePath: "/System/Library/CoreServices/SystemVersion.plist")
        XCTAssertThrowsError(try service.moveToTrash(path)) { error in
            XCTAssertEqual(error as? MacGlanzError, .protectedPath(path))
        }
        XCTAssertThrowsError(try service.restore(URL(filePath: "/tmp/none"), to: URL(filePath: "/usr/lib/x"))) { error in
            XCTAssertEqual(error as? MacGlanzError, .protectedPath(URL(filePath: "/usr/lib/x")))
        }
    }

    func testCollisionNamesCountUp() {
        let taken: Set<String> = ["/a/file.txt", "/a/file-restored.txt"]
        let free = TrashRestorer.availableDestination(for: URL(filePath: "/a/file.txt")) {
            taken.contains($0.path(percentEncoded: false))
        }
        XCTAssertEqual(free.path(percentEncoded: false), "/a/file-restored-2.txt")
        let folder = TrashRestorer.availableDestination(for: URL(filePath: "/a/Cache")) { $0.lastPathComponent == "Cache" }
        XCTAssertEqual(folder.lastPathComponent, "Cache-restored")
    }

    func testRestoreCreatesMissingParentFolders() throws {
        let store = MockFileStore()
        store.addFileData("/store/Trash/blob", Data("x".utf8))
        let trashed = URL(filePath: "/store/Trash/blob")
        let destination = URL(filePath: "/store/home/Library/Caches/app/blob")

        let restored = try TrashRestorer.restore(
            trashed, to: destination, homeDirectory: URL(filePath: "/store/home"), store: store
        )

        XCTAssertTrue(store.exists(restored))
        XCTAssertFalse(store.exists(trashed))
    }

    func testMoveToTrashOfAMissingFileIsATrashFailure() {
        let service = FileManagerTrashService(store: MockFileStore(), homeDirectory: URL(filePath: "/Users/test"))
        let missing = URL(filePath: "/Users/test/Documents/gone.txt")

        XCTAssertThrowsError(try service.moveToTrash(missing)) { error in
            guard case .trashFailed(let url, _) = error as? MacGlanzError else {
                return XCTFail("expected trashFailed, got \(error)")
            }
            XCTAssertEqual(url, missing)
        }
    }

    func testRestoreOfAMissingTrashItemIsNotFound() {
        let service = FileManagerTrashService(store: MockFileStore(), homeDirectory: URL(filePath: "/Users/test"))
        let missing = URL(filePath: "/Users/test/.Trash/gone")

        XCTAssertThrowsError(try service.restore(missing, to: URL(filePath: "/Users/test/Documents/gone"))) { error in
            XCTAssertEqual(error as? MacGlanzError, .notFound(missing))
        }
    }

    func testMoveToTrashMovesTheFileIntoTheTrash() throws {
        let store = MockFileStore()
        store.addFile("/Users/test/Documents/report.pdf", size: 500)
        let service = FileManagerTrashService(store: store, homeDirectory: URL(filePath: "/Users/test"))
        let path = URL(filePath: "/Users/test/Documents/report.pdf")

        let trashURL = try service.moveToTrash(path)

        XCTAssertEqual(trashURL.lastPathComponent, "report.pdf")
        XCTAssertTrue(trashURL.path(percentEncoded: false).hasPrefix("/.Trash/"))
        XCTAssertEqual(store.trashed, [path])
        XCTAssertFalse(store.exists(path))
    }

    func testRestoreToAnOccupiedNameGetsTheRestoredSuffix() throws {
        let store = MockFileStore()
        store.addFileData("/Users/test/.Trash/blob", Data("x".utf8))
        store.addFile("/Users/test/Documents/blob", size: 1)
        let service = FileManagerTrashService(store: store, homeDirectory: URL(filePath: "/Users/test"))

        let restored = try service.restore(
            URL(filePath: "/Users/test/.Trash/blob"), to: URL(filePath: "/Users/test/Documents/blob")
        )

        XCTAssertEqual(restored.lastPathComponent, "blob-restored")
        XCTAssertTrue(store.exists(restored))
        XCTAssertTrue(store.exists(URL(filePath: "/Users/test/Documents/blob")), "the original stays")
    }

    func testRestoreWrapsAMoveFailure() {
        let store = FailingMoveStore()
        store.addFileData("/store/Trash/blob", Data("x".utf8))
        let service = FileManagerTrashService(store: store, homeDirectory: URL(filePath: "/store/home"))

        XCTAssertThrowsError(try service.restore(URL(filePath: "/store/Trash/blob"), to: URL(filePath: "/store/home/blob"))) { error in
            guard case .restoreFailed = error as? MacGlanzError else {
                return XCTFail("expected restoreFailed, got \(error)")
            }
        }
    }
}

/// A store whose move always fails, to reach the restore error path. Fresh per test.
private final class FailingMoveStore: FileStore {
    private let base = MockFileStore()

    func attributes(of url: URL) throws -> FileAttributes { try base.attributes(of: url) }
    func contentsOfDirectory(at url: URL) throws -> [URL] { try base.contentsOfDirectory(at: url) }
    func data(contentsOf url: URL) throws -> Data { try base.data(contentsOf: url) }
    func readChunks(of url: URL, size: Int, _ body: (Data) throws -> Void) throws {
        try base.readChunks(of: url, size: size, body)
    }
    func identity(of url: URL) throws -> FileIdentity? { try base.identity(of: url) }
    func exists(_ url: URL) -> Bool { base.exists(url) }
    func createDirectory(at url: URL) throws { try base.createDirectory(at: url) }
    func createFileIfMissing(at url: URL) throws { try base.createFileIfMissing(at: url) }
    func write(_ data: Data, to url: URL) throws { try base.write(data, to: url) }
    func append(_ data: Data, to url: URL) throws { try base.append(data, to: url) }
    func removeItem(at url: URL) throws { try base.removeItem(at: url) }
    func moveItem(at source: URL, to destination: URL) throws {
        throw CocoaError(.fileWriteUnknown)
    }
    func trashItem(at path: URL) throws -> URL { try base.trashItem(at: path) }
    func shred(at url: URL, passes: Int, isAllowed: (URL) -> Bool) throws {
        try base.shred(at: url, passes: passes, isAllowed: isAllowed)
    }
    func withExclusiveAccess<Value>(to url: URL, _ body: () throws -> Value) throws -> Value { try body() }

    func addFileData(_ path: String, _ data: Data) { base.addFileData(path, data) }
}
