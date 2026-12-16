// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import TestingUtilities
import XCTest

final class DiskSnapshotBuilderTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testCollectsFilesSortedByPathAndSkipsLinksAndEmptyFiles() async {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/b.txt", size: 20)
        fileSystem.addFile("/Users/test/a/x.txt", size: 10)
        fileSystem.addFile("/Users/test/empty.txt", size: 0)
        fileSystem.addSymbolicLink("/Users/test/link")
        let builder = DiskSnapshotBuilder(fileSystem: fileSystem, ignore: IgnoreList())
        let snapshot = await builder.capture(root: URL(filePath: "/Users/test"), takenAt: now)
        XCTAssertEqual(snapshot.takenAt, now)
        XCTAssertEqual(snapshot.entries, [
            PathSize(path: "/Users/test/a/x.txt", size: 10),
            PathSize(path: "/Users/test/b.txt", size: 20)
        ])
    }

    func testSkipsIgnoredPathsAndUnreadableFolders() async {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/keep.txt", size: 5)
        fileSystem.addFile("/Users/test/skip/inner.txt", size: 50)
        fileSystem.addUnreadableDirectory("/Users/test/locked")
        fileSystem.addFile("/Users/test/locked/hidden.txt", size: 99)
        let ignore = IgnoreList(paths: [URL(filePath: "/Users/test/skip")])
        let builder = DiskSnapshotBuilder(fileSystem: fileSystem, ignore: ignore)
        let snapshot = await builder.capture(root: URL(filePath: "/Users/test"), takenAt: now)
        XCTAssertEqual(snapshot.entries, [PathSize(path: "/Users/test/keep.txt", size: 5)])
    }

    func testKeepsOnlyTheLargestEntriesWhenCapped() async {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/small", size: 1)
        fileSystem.addFile("/Users/test/big", size: 100)
        fileSystem.addFile("/Users/test/mid", size: 10)
        let builder = DiskSnapshotBuilder(fileSystem: fileSystem, ignore: IgnoreList(), maxEntries: 2)
        let snapshot = await builder.capture(root: URL(filePath: "/Users/test"), takenAt: now)
        XCTAssertEqual(snapshot.entries, [
            PathSize(path: "/Users/test/big", size: 100),
            PathSize(path: "/Users/test/mid", size: 10)
        ])
    }

    func testMissingRootProducesAnEmptySnapshot() async {
        let builder = DiskSnapshotBuilder(fileSystem: MockFileStore(), ignore: IgnoreList())
        let snapshot = await builder.capture(root: URL(filePath: "/does/not/exist"), takenAt: now)
        XCTAssertEqual(snapshot.entries, [])
    }
}
