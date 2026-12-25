// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import MacGlanzScan
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-005 REQ-STO-07: what the categories of the storage bar add up from.
final class StorageMeasurerTests: XCTestCase {
    private let home = URL(filePath: "/Users/me", directoryHint: .isDirectory)

    private func measure(_ fileSystem: MockFileStore, used: Int64 = 10_000) async -> [String: Int64] {
        let segments = await StorageMeasurer.measureCategories(home: home, index: DiskIndex(fileSystem: fileSystem), used: used)
        return Dictionary(uniqueKeysWithValues: segments.map { ($0.id, $0.size) })
    }

    func testEveryByteIsCountedInOneCategoryOnly() async {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/System/core", size: 1)
        fileSystem.addFile("/System/Library/AssetsV2/com_apple_MobileAsset_iOSSimulatorRuntime/image", size: 2)
        fileSystem.addFile("/Applications/app", size: 4)
        fileSystem.addFile("/Users/me/Library/Developer/simulator", size: 8)
        fileSystem.addFile("/Library/Developer/tools", size: 16)
        fileSystem.addFile("/Users/me/Library/Caches/cache", size: 32)
        fileSystem.addFile("/Library/Fonts/font", size: 64)
        fileSystem.addFile("/private/logs/build", size: 128)
        fileSystem.addFile("/opt/tool", size: 256)
        fileSystem.addFile("/Users/Shared/file", size: 512)
        fileSystem.addFile("/Users/me/projects/code", size: 1024)
        fileSystem.addFile("/Users/me/Downloads/file", size: 3)
        fileSystem.addFile("/Users/other/file", size: 5)

        let sizes = await measure(fileSystem)

        XCTAssertEqual(sizes["system"], 1)
        XCTAssertEqual(sizes["apps"], 4)
        XCTAssertEqual(sizes["developer"], 2 + 8 + 16)
        XCTAssertEqual(sizes["appData"], 32)
        XCTAssertEqual(sizes["shared"], 64 + 128 + 256 + 512)
        XCTAssertEqual(sizes["homeFiles"], 1024)
        XCTAssertEqual(sizes["downloads"], 3)
        XCTAssertEqual(sizes["otherUsers"], 5)
        XCTAssertEqual(sizes["other"], 10_000 - 2_055)
    }

    func testCategoriesWithNothingInThemAreLeftOutButPersonalFoldersStay() async {
        let sizes = await measure(MockFileStore())

        XCTAssertNil(sizes["developer"])
        XCTAssertNil(sizes["otherUsers"])
        XCTAssertEqual(sizes["photos"], 0)
        XCTAssertEqual(sizes["other"], 10_000)
    }

    func testOtherNeverGoesBelowZero() async {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Applications/app", size: 50)

        let sizes = await measure(fileSystem, used: 10)

        XCTAssertNil(sizes["other"])
    }
}
