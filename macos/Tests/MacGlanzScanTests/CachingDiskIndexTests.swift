// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import Synchronization
import TestingUtilities
import XCTest

/// A fake file system with explicit mtimes and a per-folder read counter.
private final class FakeFS: FileSystemProviding, @unchecked Sendable {
    private struct State {
        var attributes: [String: FileAttributes] = [
            "/": FileAttributes(kind: .directory, modifiedAt: Date(timeIntervalSince1970: 1_000))
        ]
        var children: [String: [String]] = [:]
        var reads: [String: Int] = [:]
    }

    private let state = Mutex(State())
    private let epoch = Date(timeIntervalSince1970: 1_000)

    func addDirectory(_ path: String, modifiedAt: Date? = nil) {
        let path = PathMath.normalized(path)
        state.withLock { state in
            makeParents(of: path, in: &state)
            state.attributes[path] = FileAttributes(kind: .directory, modifiedAt: modifiedAt ?? epoch)
            let parent = parent(of: path)
            if state.children[parent]?.contains(path) != true {
                state.children[parent, default: []].append(path)
            }
        }
    }

    func addFile(_ path: String, size: Int64, modifiedAt: Date? = nil) {
        let path = PathMath.normalized(path)
        state.withLock { state in
            makeParents(of: path, in: &state)
            state.attributes[path] = FileAttributes(kind: .file, size: size, modifiedAt: modifiedAt ?? epoch)
            let parent = parent(of: path)
            state.children[parent, default: []].append(path)
        }
    }

    func addSymbolicLink(_ path: String) {
        let path = PathMath.normalized(path)
        state.withLock { state in
            makeParents(of: path, in: &state)
            state.attributes[path] = FileAttributes(kind: .symbolicLink)
            state.children[parent(of: path), default: []].append(path)
        }
    }

    /// Simulates a change inside `path`: its mtime moves on, like a real file system's.
    func touch(_ path: String, at date: Date) {
        state.withLock { state in
            guard let attributes = state.attributes[PathMath.normalized(path)] else { return }
            state.attributes[PathMath.normalized(path)] = FileAttributes(
                kind: attributes.kind, size: attributes.size, modifiedAt: date
            )
        }
    }

    func reads(of path: String) -> Int {
        state.withLock { $0.reads[PathMath.normalized(path)] ?? 0 }
    }

    func attributes(of url: URL) throws -> FileAttributes {
        let path = PathMath.path(of: url)
        guard let attributes = state.withLock({ $0.attributes[path] }) else { throw MacGlanzError.notFound(url) }
        return attributes
    }

    func contentsOfDirectory(at url: URL) throws -> [URL] {
        let path = PathMath.path(of: url)
        return try state.withLock { state in
            guard state.attributes[path]?.kind == .directory else { throw MacGlanzError.notFound(url) }
            state.reads[path, default: 0] += 1
            return (state.children[path] ?? []).sorted().map { URL(filePath: $0) }
        }
    }

    func data(contentsOf url: URL) throws -> Data {
        throw MacGlanzError.notFound(url)
    }

    private func makeParents(of path: String, in state: inout State) {
        var parts = Array(path.split(separator: "/").map(String.init).dropLast())
        var current = ""
        while !parts.isEmpty {
            current += "/" + parts.removeFirst()
            if state.attributes[current] == nil {
                state.attributes[current] = FileAttributes(kind: .directory, modifiedAt: epoch)
                let parent = parent(of: current)
                state.children[parent, default: []].append(current)
            }
        }
    }

    private func parent(of path: String) -> String {
        guard let index = path.lastIndex(of: "/"), index != path.startIndex else { return "/" }
        return String(path[..<index])
    }
}

/// SPEC-003 REQ-SCN-05: repeat measurements reuse the mtime/size cache instead of re-walking
/// unchanged folders; changed folders are re-measured; the cache persists across instances.
final class CachingDiskIndexTests: XCTestCase {
    private func makeIndex(fileSystem: FakeFS, store: MockFileStore = MockFileStore()) -> CachingDiskIndex {
        CachingDiskIndex(
            fileSystem: fileSystem, store: store, cacheURL: URL(filePath: "/cache/disk-index-cache.json")
        )
    }

    private func makeTree() -> FakeFS {
        let fakeFS = FakeFS()
        fakeFS.addDirectory("/home")
        fakeFS.addDirectory("/home/keep")
        fakeFS.addFile("/home/keep/a.txt", size: 10)
        fakeFS.addDirectory("/home/change")
        fakeFS.addFile("/home/change/b.txt", size: 20)
        fakeFS.addSymbolicLink("/home/link")
        return fakeFS
    }

    func testRepeatMeasureDoesNotReWalkUnchangedFolders() {
        let fakeFS = makeTree()
        let index = makeIndex(fileSystem: fakeFS)
        XCTAssertEqual(index.size(of: URL(filePath: "/home")), 30)
        let readsAfterFirst = fakeFS.reads(of: "/home")
        XCTAssertEqual(index.size(of: URL(filePath: "/home")), 30)
        XCTAssertEqual(fakeFS.reads(of: "/home"), readsAfterFirst, "the unchanged root is served from the cache")
        XCTAssertEqual(fakeFS.reads(of: "/home/keep"), 1, "no subfolder is walked again either")
    }

    func testChangedFolderIsReMeasuredButUnchangedSiblingIsNot() {
        let fakeFS = makeTree()
        let index = makeIndex(fileSystem: fakeFS)
        XCTAssertEqual(index.size(of: URL(filePath: "/home")), 30)
        // A new file appears in /home/change; both folders' mtimes move on.
        fakeFS.addFile("/home/change/c.txt", size: 5, modifiedAt: Date(timeIntervalSince1970: 2_000))
        fakeFS.touch("/home/change", at: Date(timeIntervalSince1970: 2_000))
        fakeFS.touch("/home", at: Date(timeIntervalSince1970: 2_000))
        XCTAssertEqual(index.size(of: URL(filePath: "/home")), 35)
        XCTAssertEqual(fakeFS.reads(of: "/home/change"), 2, "the changed folder is walked again")
        XCTAssertEqual(fakeFS.reads(of: "/home/keep"), 1, "the unchanged sibling is still cached")
    }

    func testCacheIsPersistedAndReusedByANewInstance() {
        let fakeFS = makeTree()
        let store = MockFileStore()
        XCTAssertEqual(makeIndex(fileSystem: fakeFS, store: store).size(of: URL(filePath: "/home")), 30)
        let readsBefore = fakeFS.reads(of: "/home")
        // A new index over the same cache file (app restart) must not walk again.
        XCTAssertEqual(makeIndex(fileSystem: fakeFS, store: store).size(of: URL(filePath: "/home")), 30)
        XCTAssertEqual(fakeFS.reads(of: "/home"), readsBefore)
    }

    func testMissingPathsAndLinksAreZeroAndCorruptCacheStartsEmpty() {
        let fakeFS = makeTree()
        let store = MockFileStore()
        store.addFileData("/cache/disk-index-cache.json", Data("not json".utf8))
        let index = makeIndex(fileSystem: fakeFS, store: store)
        XCTAssertEqual(index.size(of: URL(filePath: "/does/not/exist")), 0)
        XCTAssertEqual(index.size(of: URL(filePath: "/home/link")), 0)
        XCTAssertEqual(index.size(of: URL(filePath: "/home")), 30, "a corrupt cache file is ignored")
    }

    func testDefaultCacheLocationPointsIntoApplicationSupportUnderTheBundleID() {
        let url = CachingDiskIndex.defaultCacheLocation(bundleID: "com.example.test")
        XCTAssertEqual(url.lastPathComponent, "disk-index-cache.json")
        XCTAssertEqual(url.deletingLastPathComponent().lastPathComponent, "com.example.test")
    }

    func testDoesNotWalkIntoOtherVolumeFolders() {
        let fakeFS = FakeFS()
        fakeFS.addFile("/System/file", size: 5)
        fakeFS.addFile("/System/Volumes/Data/Users/x/file", size: 1000)
        fakeFS.addFile("/Volumes/External/file", size: 2000)
        let index = makeIndex(fileSystem: fakeFS)
        XCTAssertEqual(index.size(of: URL(filePath: "/System")), 5)
        XCTAssertEqual(index.size(of: URL(filePath: "/")), 5)
        XCTAssertEqual(index.size(of: URL(filePath: "/Volumes")), 2000)
        XCTAssertEqual(index.size(of: URL(filePath: "/System/Volumes")), 1000)
    }
}
