// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Synchronization
import XCTest

@testable import MacGlanzCore

/// SPEC-023 REQ-MAS-04…06 with a fake resolver: the bookmark is just the path as bytes.
final class FolderGrantStoreTests: XCTestCase {
    private struct Missing: Error {}

    final class Fake: BookmarkResolving {
        let gone = Mutex(Set<String>())
        let stale = Mutex(Set<String>())
        let open = Mutex(0)
        let started = Mutex(0)

        func makeBookmark(for url: URL) throws -> Data { Data(url.path.utf8) }

        func resolve(_ bookmark: Data) throws -> (url: URL, isStale: Bool) {
            let path = String(bytes: bookmark, encoding: .utf8) ?? ""
            if gone.withLock({ $0.contains(path) }) { throw Missing() }
            return (URL(fileURLWithPath: path), stale.withLock { $0.contains(path) })
        }

        func startAccessing(_ url: URL) -> Bool {
            open.withLock { $0 += 1 }
            started.withLock { $0 += 1 }
            return true
        }

        func stopAccessing(_ url: URL) { open.withLock { $0 -= 1 } }
    }

    let fake = Fake()

    func makeStore() throws -> (FolderGrantStore, URL) {
        let dir = FileManager.default.temporaryDirectory.appending(path: "grants-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "grants.json")
        return (FolderGrantStore(fileURL: file, resolver: fake), file)
    }

    func folder(_ name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "gf-\(UUID().uuidString)").appending(path: name)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        return url
    }

    func testAGrantIsSavedAndReadAgain() throws {
        let (store, file) = try makeStore()
        let downloads = try folder("Downloads")

        guard case .added(let grant) = store.add(downloads) else { return XCTFail("not added") }

        XCTAssertEqual(grant.displayName, "Downloads")
        XCTAssertEqual(FolderGrantStore(fileURL: file, resolver: fake).grants, [grant])
    }

    func testAFolderInsideAGrantIsAlreadyCovered() throws {
        let (store, _) = try makeStore()
        let parent = try folder("Documents")
        let child = parent.appending(path: "Sub")
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
        _ = store.add(parent)

        XCTAssertEqual(store.add(child), .alreadyCovered)
        XCTAssertEqual(store.grants.count, 1)
    }

    func testRemovingAGrantForgetsIt() throws {
        let (store, file) = try makeStore()
        guard case .added(let grant) = store.add(try folder("Desktop")) else { return XCTFail("not added") }

        store.remove(grant.id)

        XCTAssertTrue(store.grants.isEmpty)
        XCTAssertTrue(FolderGrantStore(fileURL: file, resolver: fake).grants.isEmpty)
        XCTAssertNil(store.withAccess(to: grant.id) { _ in 1 })
    }

    func testAMovedFolderNeedsAttentionAndIsNotAccessed() throws {
        let (store, _) = try makeStore()
        let url = try folder("Gone")
        guard case .added(let grant) = store.add(url) else { return XCTFail("not added") }
        let before = fake.started.withLock { $0 }
        fake.gone.withLock { _ = $0.insert(url.standardizedFileURL.resolvingSymlinksInPath().path) }

        XCTAssertEqual(store.status(of: grant), .needsAttention)
        XCTAssertNil(store.withAccess(to: grant.id) { _ in 1 })
        XCTAssertEqual(fake.started.withLock { $0 }, before)
    }

    func testAStaleBookmarkIsMadeAgain() throws {
        let (store, _) = try makeStore()
        let url = try folder("Stale")
        guard case .added(let grant) = store.add(url) else { return XCTFail("not added") }
        fake.stale.withLock { _ = $0.insert(url.standardizedFileURL.resolvingSymlinksInPath().path) }

        guard case .ready = store.status(of: grant) else { return XCTFail("not ready") }
        XCTAssertEqual(store.grants.count, 1)
    }

    func testAccessIsAlwaysStopped() throws {
        let (store, _) = try makeStore()
        guard case .added(let grant) = store.add(try folder("Pics")) else { return XCTFail("not added") }

        let value = store.withAccess(to: grant.id) { url in url.lastPathComponent }

        XCTAssertEqual(value, "Pics")
        XCTAssertEqual(fake.open.withLock { $0 }, 1, "only the grant's own access stays open")
        store.remove(grant.id)
        XCTAssertEqual(fake.open.withLock { $0 }, 0)
    }

    func testAFailingBookmarkIsReported() throws {
        struct Broken: BookmarkResolving {
            func makeBookmark(for url: URL) throws -> Data { throw CocoaError(.fileReadNoPermission) }
            func resolve(_ bookmark: Data) throws -> (url: URL, isStale: Bool) { throw CocoaError(.fileReadUnknown) }
            func startAccessing(_ url: URL) -> Bool { false }
            func stopAccessing(_ url: URL) {}
        }
        let file = FileManager.default.temporaryDirectory.appending(path: "x-\(UUID()).json")
        let store = FolderGrantStore(fileURL: file, resolver: Broken())

        XCTAssertEqual(store.add(try folder("A")), .failed)
    }
}

extension FolderGrantStoreTests {
    func testSavedGrantsAreOpenedAtStartAndListedAsReady() throws {
        let (store, file) = try makeStore()
        let url = try folder("Docs")
        _ = store.add(url)

        let again = FolderGrantStore(fileURL: file, resolver: fake)

        XCTAssertEqual(again.readyFolders.map(\.lastPathComponent), ["Docs"])
        XCTAssertEqual(fake.open.withLock { $0 }, 2)
    }
}
