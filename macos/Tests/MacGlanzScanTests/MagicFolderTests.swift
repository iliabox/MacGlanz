// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import TestingUtilities
import XCTest

/// `/.nofollow`, `/.resolve` and `/.vol` lead to files by other paths, `/.nofollow` to the whole
/// startup disk. No walk from `/` enters them; each can still be chosen as the root.
final class MagicFolderTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)
    private static let magic = ["/.nofollow", "/.resolve", "/.vol"]
    private static let size: Int64 = 200_000_000

    private struct SameHash: Hashing {
        func hash(_ url: URL) throws -> String { "same" }
    }

    private struct AllOnlineOnly: CloudFileFlagReading {
        func isOnlineOnly(_ url: URL) -> Bool { true }
    }

    private struct NoPixels: ImagePixelReading {
        func pixels(of url: URL) -> PixelBuffer? { nil }
    }

    /// One file on the disk, and one under each magic folder.
    private func disk() -> MockFileStore {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/data/photo.jpg", size: Self.size)
        for folder in Self.magic {
            fileSystem.addFile("\(folder)/data/photo.jpg", size: Self.size)
        }
        return fileSystem
    }

    private func folder(_ path: String) -> URL {
        URL(filePath: path, directoryHint: .isDirectory)
    }

    func testTheSpaceMapAndTheSizesCountTheStartupDiskOnce() async {
        let fileSystem = disk()
        let builder = SpaceMapBuilder(fileSystem: fileSystem, ignore: IgnoreList(), homeDirectory: home)
        let index = DiskIndex(fileSystem: fileSystem)

        let startup = await builder.build(root: folder("/"))

        XCTAssertEqual(startup.root.size, Self.size)
        XCTAssertEqual(startup.root.children.map(\.name), ["data"])
        XCTAssertEqual(index.size(of: folder("/")), Self.size)
        for path in Self.magic {
            let chosen = await builder.build(root: folder(path))
            XCTAssertEqual(chosen.root.size, Self.size, path)
            XCTAssertEqual(index.size(of: folder(path)), Self.size, path)
        }
    }

    func testASnapshotOfTheStartupDiskHoldsEveryFileOnce() async {
        let fileSystem = disk()
        fileSystem.addFile("/System/Volumes/Data/data/photo.jpg", size: Self.size)
        fileSystem.addFile("/Volumes/External/file", size: 1)
        let builder = DiskSnapshotBuilder(fileSystem: fileSystem, ignore: IgnoreList())

        let startup = await builder.capture(root: folder("/"), takenAt: Date())

        XCTAssertEqual(startup.entries.map(\.path), ["/data/photo.jpg"])
        for path in Self.magic {
            let chosen = await builder.capture(root: folder(path), takenAt: Date())
            XCTAssertEqual(chosen.entries.map(\.path), ["\(path)/data/photo.jpg"])
        }
    }

    func testLargeFilesAreListedOnce() async {
        let scanner = LargeOldFilesScanner(
            fileSystem: disk(), index: DiskIndex(fileSystem: disk()), roots: [folder("/")],
            ignore: IgnoreList(), homeDirectory: home
        )
        let paths = { (report: ScanReport) in report.items.map { PathMath.path(of: $0.path) } }

        let startup = await scanner.scan(ScanContext()) { _ in }

        XCTAssertEqual(paths(startup), ["/data/photo.jpg"])
        for path in Self.magic {
            let chosen = await scanner.scan(ScanContext(roots: [folder(path)])) { _ in }
            XCTAssertEqual(paths(chosen), ["\(path)/data/photo.jpg"])
        }
    }

    func testDuplicatesAreNotFoundThroughTheMagicFolders() async {
        let fileSystem = disk()
        let finder = DuplicateFinder(
            fileSystem: fileSystem, hasher: SameHash(), roots: [folder("/")], ignore: IgnoreList(), homeDirectory: home
        )

        let startup = await finder.findDuplicates(ScanContext())

        XCTAssertEqual(startup.groups, [])
        for path in Self.magic {
            fileSystem.addFile("\(path)/data/copy.jpg", size: Self.size)
            let chosen = await finder.findDuplicates(ScanContext(roots: [folder(path)]))
            XCTAssertEqual(chosen.groups.count, 1, path)
        }
    }

    func testSimilarPhotosAreNotReadThroughTheMagicFolders() async {
        let finder = SimilarPhotoFinder(
            fileSystem: disk(), pixels: NoPixels(), flags: AllOnlineOnly(), ignore: IgnoreList(), homeDirectory: home
        )

        let startup = await finder.find(roots: [folder("/")], minSize: 1)

        XCTAssertEqual(startup.placeholders.map(\.path), ["/data/photo.jpg"])
        for path in Self.magic {
            let chosen = await finder.find(roots: [folder(path)], minSize: 1)
            XCTAssertEqual(chosen.placeholders.map(\.path), ["\(path)/data/photo.jpg"])
        }
    }

    /// A magic folder chosen as the root is read, and what is protected or ignored stays so there.
    func testProtectedAndIgnoredFilesAreNotListedUnderAChosenMagicRoot() async {
        let fileSystem = MockFileStore()
        let roots = ["/.nofollow/Users/test", "/.resolve/1/Users/test"]
        for root in roots {
            for name in ["free.bin", "keep/secret.bin", "Library/Keychains/key.bin", "Library/Mail/mail.bin"] {
                fileSystem.addFile("\(root)/\(name)", size: Self.size)
            }
        }
        let scanner = LargeOldFilesScanner(
            fileSystem: fileSystem, index: DiskIndex(fileSystem: fileSystem), roots: [],
            ignore: IgnoreList(paths: [folder("/Users/test/keep")]), homeDirectory: home
        )

        for root in roots {
            let report = await scanner.scan(ScanContext(roots: [folder(root)])) { _ in }

            XCTAssertEqual(report.items.map { PathMath.path(of: $0.path) }, ["\(root)/free.bin"])
        }
    }
}
