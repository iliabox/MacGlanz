// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import TestingUtilities
import XCTest

final class DiskIndexTests: XCTestCase {
    func testSumsFolderContentsAndIgnoresLinks() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/data/a", size: 10)
        fileSystem.addFile("/data/sub/b", size: 20)
        fileSystem.addSymbolicLink("/data/link")
        let index = DiskIndex(fileSystem: fileSystem)
        XCTAssertEqual(index.size(of: URL(filePath: "/data")), 30)
        XCTAssertEqual(index.size(of: URL(filePath: "/data/a")), 10)
        XCTAssertEqual(index.size(of: URL(filePath: "/missing")), 0)
    }

    func testAFileThatGrowsDeepInsideIsCountedTheNextTime() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/data/sub/deep/log", size: 10)
        let index = DiskIndex(fileSystem: fileSystem)
        XCTAssertEqual(index.size(of: URL(filePath: "/data")), 10)

        fileSystem.addFile("/data/sub/deep/log", size: 500)

        XCTAssertEqual(index.size(of: URL(filePath: "/data")), 500)
    }

    func testTheObsoleteCacheIsRemovedAndNothingElse() {
        let location = DiskIndex.obsoleteCacheLocation(bundleID: "com.example.test")
        XCTAssertEqual(location.pathComponents.suffix(2), ["com.example.test", "disk-index-cache.json"])
        let store = MockFileStore()
        let history = location.deletingLastPathComponent().appending(component: "history.json")
        store.addFileData(PathMath.path(of: location), Data("{}".utf8))
        store.addFileData(PathMath.path(of: history), Data("[]".utf8))

        DiskIndex.removeObsoleteCache(store: store, at: location)
        DiskIndex.removeObsoleteCache(store: store, at: location)

        XCTAssertFalse(store.exists(location))
        XCTAssertTrue(store.exists(history))
    }

    func testAnExcludedFolderSeveralLevelsDownIsNotWalked() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/data/a/b/keep", size: 1)
        fileSystem.addFile("/data/a/b/skip/file", size: 100)
        let index = DiskIndex(fileSystem: fileSystem)
        let excluded = [URL(filePath: "/data/a/b/skip", directoryHint: .isDirectory)]

        let data = index.measure(of: URL(filePath: "/data", directoryHint: .isDirectory), excluding: excluded)

        XCTAssertEqual(data.bytes, 1)
    }

    func testDoesNotWalkIntoOtherVolumeFolders() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/System/file", size: 5)
        fileSystem.addFile("/System/Volumes/Data/Users/x/file", size: 1000)
        fileSystem.addFile("/Volumes/External/file", size: 2000)
        let index = DiskIndex(fileSystem: fileSystem)
        XCTAssertEqual(index.size(of: URL(filePath: "/System")), 5)
        XCTAssertEqual(index.size(of: URL(filePath: "/")), 5)
        // Measuring a volume folder itself still works.
        XCTAssertEqual(index.size(of: URL(filePath: "/Volumes")), 2000)
        XCTAssertEqual(index.size(of: URL(filePath: "/System/Volumes")), 1000)
    }

    func testAMountedDiskInsideAFolderIsNotCounted() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Library/own", size: 5)
        fileSystem.addVolume("/Library/Developer/Image")
        fileSystem.addFile("/Library/Developer/Image/runtime", size: 1000)
        let index = DiskIndex(fileSystem: fileSystem)

        let library = index.measure(of: URL(filePath: "/Library"))

        XCTAssertEqual(library.bytes, 5)
        XCTAssertTrue(library.complete, "another disk is not a missing part of this folder")
        // Measuring the mounted disk itself still works.
        XCTAssertEqual(index.size(of: URL(filePath: "/Library/Developer/Image")), 1000)
    }

    func testAlert22_DeepTreeIsIncomplete() {
        let fileSystem = MockFileStore()
        let nested = (0..<70).map { "d\($0)" }.joined(separator: "/")
        fileSystem.addFile("/deep/\(nested)/file", size: 1_000)
        fileSystem.addFile("/shallow/file", size: 10)
        let index = DiskIndex(fileSystem: fileSystem)

        let deep = index.measure(of: URL(filePath: "/deep"))
        let shallow = index.measure(of: URL(filePath: "/shallow"))

        XCTAssertFalse(deep.complete, "the walk stopped at its depth limit: the sum may be too small")
        XCTAssertEqual(shallow.bytes, 10)
        XCTAssertTrue(shallow.complete)
    }

    func testAnUnreadableFolderMakesTheSizeIncomplete() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/data/a", size: 10)
        fileSystem.addUnreadableDirectory("/data/locked")

        let measured = DiskIndex(fileSystem: fileSystem).measure(of: URL(filePath: "/data"))

        XCTAssertEqual(measured.bytes, 10)
        XCTAssertFalse(measured.complete)
    }
}
