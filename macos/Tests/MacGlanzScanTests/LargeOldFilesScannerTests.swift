// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import TestingUtilities
import XCTest

/// SPEC-005 REQ-STO-02 and REQ-STO-05: files of at least `minSize` (default 100 MB), or not
/// changed for `maxAge` (default one year) and at least 10 MB, read only,
/// never inside protected or ignored paths.
final class LargeOldFilesScannerTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 86_400

    private func scan(
        _ fileSystem: MockFileStore, roots: [String] = ["/Users/test"], excluding: [String] = [],
        ignore: IgnoreList = IgnoreList(), context: ScanContext = ScanContext()
    ) async -> ScanReport {
        let scanner = LargeOldFilesScanner(
            fileSystem: fileSystem, index: DiskIndex(fileSystem: fileSystem),
            roots: roots.map { URL(filePath: $0, directoryHint: .isDirectory) },
            excluding: excluding.map { URL(filePath: $0, directoryHint: .isDirectory) },
            ignore: ignore, homeDirectory: home, clock: MockClock(now)
        )
        return await scanner.scan(context)
    }

    private func names(_ report: ScanReport) -> [String] {
        report.items.map(\.path.lastPathComponent).sorted()
    }

    func testEveryRootIsWalked() async {
        let fileSystem = MockFileStore()
        for folder in ["/Volumes/one", "/Volumes/two", "/Volumes/three"] {
            fileSystem.addFile(folder + "/a", size: 200_000_000, modifiedAt: now)
            fileSystem.addFile(folder + "/b", size: 200_000_000, modifiedAt: now)
        }

        let report = await scan(fileSystem, roots: ["/Volumes/one", "/Volumes/two", "/Volumes/three"])

        XCTAssertEqual(report.items.count, 6)
    }

    /// A shared file is listed for what it takes and promises only what removal frees.
    func testSharedFilesAndPackagesPromiseOnlyWhatRemovalFrees() async {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Movies/clone.mov", size: 200_000_000, modifiedAt: now)
        fileSystem.setFreeableLimit("/Users/test/Movies/clone.mov", 0)
        fileSystem.addFile("/Users/test/Movies/Editor.app/Contents/own", size: 100_000_000, modifiedAt: now)
        fileSystem.addFile("/Users/test/Movies/Editor.app/Contents/shared", size: 300_000_000, modifiedAt: now)
        fileSystem.setFreeableLimit("/Users/test/Movies/Editor.app/Contents/shared", 1_000_000)

        let report = await scan(fileSystem)

        let figures = Dictionary(uniqueKeysWithValues: report.items.map { ($0.path.lastPathComponent, [$0.size, $0.sizeOnDisk]) })
        XCTAssertEqual(figures, ["clone.mov": [0, 200_000_000], "Editor.app": [101_000_000, 400_000_000]])
        XCTAssertEqual(report.totalBytes, 101_000_000)
    }

    func testFindsLargeAndOldFilesWithTheDefaults() async {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Movies/big.mov", size: 200_000_000, modifiedAt: now)
        fileSystem.addFile("/Users/test/Documents/old.txt", size: 20_000_000, modifiedAt: now - 730 * day)
        fileSystem.addFile("/Users/test/Documents/new.txt", size: 2_000, modifiedAt: now - 10 * day)

        let report = await scan(fileSystem)

        XCTAssertEqual(names(report), ["big.mov", "old.txt"])
        XCTAssertTrue(report.items.allSatisfy { $0.category == .largeOldFiles })
        XCTAssertEqual(report.items.first { $0.path.lastPathComponent == "old.txt" }?.modifiedAt, now - 730 * day)
    }

    func testTheDefaultsAreOneHundredMegabytesOrOneYearFromTenMegabytes() async {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/a/just-big", size: 100_000_000, modifiedAt: now)
        fileSystem.addFile("/Users/test/a/almost-big", size: 99_999_999, modifiedAt: now)
        fileSystem.addFile("/Users/test/a/just-old", size: 10_000_000, modifiedAt: now - 366 * day)
        fileSystem.addFile("/Users/test/a/almost-old", size: 10_000_000, modifiedAt: now - 364 * day)
        fileSystem.addFile("/Users/test/a/old-but-small", size: 9_999_999, modifiedAt: now - 3_650 * day)

        let report = await scan(fileSystem)

        XCTAssertEqual(names(report), ["just-big", "just-old"])
    }

    /// The whole home folder except ~/Library.
    func testExcludedFoldersAreNeverEntered() async {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Containers/app/huge.db", size: 900_000_000, modifiedAt: now)
        fileSystem.addFile("/Users/test/Movies/big.mov", size: 200_000_000, modifiedAt: now)

        let report = await scan(fileSystem, excluding: ["/Users/test/Library"])

        XCTAssertEqual(names(report), ["big.mov"])
        XCTAssertTrue(report.warnings.isEmpty, "an excluded folder is not a problem")
    }

    func testTheScanContextCanSetOtherLimits() async {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/a/ten-mb", size: 10_000_000, modifiedAt: now)
        fileSystem.addFile("/Users/test/a/month-old", size: 10_000_000, modifiedAt: now - 40 * day)

        let report = await scan(fileSystem, context: ScanContext(minSize: 5_000_000, olderThan: now - 30 * day))

        XCTAssertEqual(names(report), ["month-old", "ten-mb"])
    }

    func testProtectedIgnoredTrashedAndLinkedPathsAreNeverReported() async {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Keep/big", size: 500_000_000, modifiedAt: now)
        fileSystem.addFile("/Users/test/.Trash/big", size: 500_000_000, modifiedAt: now)
        fileSystem.addSymbolicLink("/Users/test/link")
        fileSystem.addFile("/Users/test/Movies/big", size: 500_000_000, modifiedAt: now)

        let report = await scan(fileSystem, ignore: IgnoreList(paths: [URL(filePath: "/Users/test/Keep")]))

        XCTAssertEqual(report.items.map { PathMath.path(of: $0.path) }, ["/Users/test/Movies/big"])
    }

    func testAProtectedRootIsSkippedWithAWarning() async {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/System/Library/big", size: 500_000_000, modifiedAt: now)

        let report = await scan(fileSystem, roots: ["/System"])

        XCTAssertTrue(report.items.isEmpty)
        XCTAssertEqual(report.warnings.count, 1)
    }

    /// Moving one file out of a Photos library or an app would break it, so packages are
    /// never opened: a large package is reported as one item with its total size.
    func testPackagesAreReportedWholeAndNeverOpened() async {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Pictures/Photos Library.photoslibrary/originals/a.heic", size: 150_000_000, modifiedAt: now)
        fileSystem.addFile("/Users/test/Pictures/Photos Library.photoslibrary/originals/b.heic", size: 50_000_000, modifiedAt: now)
        fileSystem.addFile("/Users/test/Applications/Tiny.app/Contents/MacOS/Tiny", size: 1_000, modifiedAt: now)

        let report = await scan(fileSystem)

        XCTAssertEqual(report.items.map(\.path.lastPathComponent), ["Photos Library.photoslibrary"])
        XCTAssertEqual(report.items.first?.size, 200_000_000)
    }

    func testAnUnreadableFolderIsAWarningAndTheScanGoesOn() async {
        let fileSystem = MockFileStore()
        fileSystem.addUnreadableDirectory("/Users/test/Private")
        fileSystem.addFile("/Users/test/Movies/big", size: 500_000_000, modifiedAt: now)

        let report = await scan(fileSystem)

        XCTAssertEqual(names(report), ["big"])
        XCTAssertEqual(report.warnings.count, 1)
    }

    func testAMissingRootIsNotAnError() async {
        let report = await scan(MockFileStore(), roots: ["/Users/test/Nowhere"])

        XCTAssertTrue(report.items.isEmpty)
        XCTAssertTrue(report.warnings.isEmpty)
    }

    /// A package is offered whole, so it is left out when something inside is ignored.
    func testAPackageWithAnIgnoredPathInsideIsLeftOut() async {
        let fileSystem = MockFileStore()
        let library = "/Users/test/Pictures/Old.photoslibrary"
        fileSystem.addFile(library + "/originals/a.heic", size: 900_000_000, modifiedAt: now)

        let offered = await scan(fileSystem)
        let kept = await scan(fileSystem, ignore: IgnoreList(paths: [URL(filePath: library + "/originals")]))

        XCTAssertEqual(offered.items.count, 1)
        XCTAssertEqual(kept.items, [])
    }

    /// REQ-SAF-03: a path the user ignores is left out from the next scan on.
    func testAPathIgnoredBetweenScansIsLeftOutNextTime() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Movies/keep.mov", size: 500_000_000, modifiedAt: now)
        let store = InMemoryIgnoreListStore()
        let scanner = LargeOldFilesScanner(
            fileSystem: fileSystem, index: DiskIndex(fileSystem: fileSystem),
            roots: [home], ignore: store, homeDirectory: home, clock: MockClock(now)
        )
        let first = await scanner.scan(ScanContext())
        XCTAssertEqual(first.items.count, 1)

        try store.add(path: URL(filePath: "/Users/test/Movies/keep.mov"))
        let second = await scanner.scan(ScanContext())

        XCTAssertTrue(second.items.isEmpty)
    }
}
