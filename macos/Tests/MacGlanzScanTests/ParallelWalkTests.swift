// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import TestingUtilities
import XCTest

/// Folders are read several at a time; what a walk answers must not depend on who read what.
final class ParallelWalkTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    /// Wide at the top, deeper than the levels shared between threads, with unreadable folders.
    private func tree() -> MockFileStore {
        let fileSystem = MockFileStore()
        fileSystem.addDirectory("/Users")
        fileSystem.addDirectory("/Users/test")
        for folder in 10..<30 {
            var path = "/Users/test/f\(folder)"
            fileSystem.addDirectory(path)
            fileSystem.addUnreadableDirectory(path + "/locked")
            for level in 0..<10 {
                fileSystem.addFile(path + "/a", size: Int64(folder))
                fileSystem.addFile(path + "/b", size: Int64(level + 1))
                path += "/d"
                fileSystem.addDirectory(path)
            }
        }
        return fileSystem
    }

    private let total: Int64 = (10..<30).reduce(0) { $0 + Int64($1) * 10 + 55 }

    func testEveryWalkAddsUpTheSameTreeInTheSameOrder() async {
        let fileSystem = tree()
        let builder = SpaceMapBuilder(fileSystem: fileSystem, ignore: IgnoreList(), homeDirectory: home)

        let map = await builder.build(root: home)
        let snapshot = await DiskSnapshotBuilder(fileSystem: fileSystem, ignore: IgnoreList())
            .capture(root: home, takenAt: .now)
        let index = DiskIndex(fileSystem: fileSystem).measure(of: home)

        XCTAssertEqual(map.root.size, total)
        XCTAssertEqual(map.warnings.count, 20)
        XCTAssertEqual(map.warnings, map.warnings.sorted(), "warnings come in the order of the listing")
        XCTAssertEqual(snapshot.entries.count, 400)
        XCTAssertEqual(snapshot.entries.reduce(0) { $0 + $1.size }, total)
        XCTAssertEqual(index.bytes, total)
        XCTAssertFalse(index.complete, "a locked folder is left out")
    }

    func testFilesOfOneSizeAreKeptInTheOrderOfTheListing() async {
        let fileSystem = MockFileStore()
        for name in ["c", "a", "d", "b"] {
            fileSystem.addFile("/Users/test/" + name, size: 5)
        }

        let snapshot = await DiskSnapshotBuilder(fileSystem: fileSystem, ignore: IgnoreList(), maxEntries: 2)
            .capture(root: home, takenAt: .now)

        XCTAssertEqual(snapshot.entries.map(\.path), ["/Users/test/a", "/Users/test/b"])
    }

    func testACancelledWalkReadsNothing() async {
        let fileSystem = tree()
        let home = home

        let found = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await DiskSnapshotBuilder(fileSystem: fileSystem, ignore: IgnoreList())
                .capture(root: home, takenAt: .now)
        }.value

        XCTAssertEqual(found.entries, [])
    }
}
