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
}
