// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import TestingUtilities
import XCTest

/// SPEC-005 REQ-STO-01/05: the Space Map tree on an in-memory file tree. Folders are summed,
/// the largest children are kept and the rest folded into one node, packages stay whole,
/// protected paths are marked read-only and ignored paths are left out.
final class SpaceMapBuilderTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    private func build(
        _ fileSystem: MockFileStore, root: String = "/Users/test", ignore: IgnoreList = IgnoreList(),
        maxChildren: Int = 10, detailDepth: Int = 8
    ) async -> SpaceMap {
        let builder = SpaceMapBuilder(
            fileSystem: fileSystem, ignore: ignore, homeDirectory: home, maxChildren: maxChildren, detailDepth: detailDepth
        )
        return await builder.build(root: URL(filePath: root, directoryHint: .isDirectory))
    }

    private func child(_ node: SpaceNode, _ name: String) throws -> SpaceNode {
        try XCTUnwrap(node.children.first { $0.name == name }, "no \(name) in \(node.children.map(\.name))")
    }

    func testFoldersAreSummedAndChildrenSortedLargestFirst() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Movies/a.mov", size: 500)
        fileSystem.addFile("/Users/test/Movies/b.mov", size: 300)
        fileSystem.addFile("/Users/test/notes.txt", size: 50)
        fileSystem.addFile("/Users/test/Music/x/y.mp3", size: 1000)

        let map = await build(fileSystem)

        XCTAssertEqual(map.root.size, 1850)
        XCTAssertEqual(map.root.kind, .directory)
        XCTAssertEqual(map.root.children.map(\.name), ["Music", "Movies", "notes.txt"])
        XCTAssertEqual(try child(map.root, "Movies").size, 800)
        XCTAssertEqual(try child(map.root, "notes.txt").kind, .file)
        XCTAssertEqual(try child(try child(map.root, "Music"), "x").size, 1000)
    }

    /// Boxes show what things take; what removal frees is summed beside it, and shrinks with a removal.
    func testSharedSpaceIsCountedApart() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Movies/a.mov", size: 500)
        fileSystem.addFile("/Users/test/Movies/clone.mov", size: 500)
        fileSystem.setFreeableLimit("/Users/test/Movies/clone.mov", 0)
        fileSystem.addFile("/Users/test/Editor.app/binary", size: 300)
        fileSystem.setFreeableLimit("/Users/test/Editor.app/binary", 10)

        let map = await build(fileSystem)
        let movies = try child(map.root, "Movies")

        XCTAssertEqual([movies.size, movies.freeableSize], [1000, 500])
        XCTAssertEqual(try child(map.root, "Editor.app").freeableSize, 10)
        XCTAssertEqual([map.root.size, map.root.freeableSize], [1300, 510])
        let after = map.root.removing(try child(movies, "clone.mov").path)
        XCTAssertEqual([after.size, after.freeableSize], [800, 510])
    }

    func testSmallChildrenAreFoldedIntoOneNode() async throws {
        let fileSystem = MockFileStore()
        for index in 1...5 { fileSystem.addFile("/Users/test/f\(index)", size: Int64(index * 100)) }

        let map = await build(fileSystem, maxChildren: 2)

        XCTAssertEqual(map.root.children.map(\.name), ["f5", "f4", SpaceNode.othersName])
        let others = try XCTUnwrap(map.root.children.last)
        XCTAssertEqual(others.kind, .others(count: 3))
        XCTAssertEqual(others.size, 600)
        XCTAssertEqual(map.root.size, 1500)
    }

    func testPackagesStayWhole() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Pictures/Photos Library.photoslibrary/db/a", size: 700)
        fileSystem.addFile("/Users/test/Pictures/Photos Library.photoslibrary/b", size: 300)

        let map = await build(fileSystem)

        let library = try child(try child(map.root, "Pictures"), "Photos Library.photoslibrary")
        XCTAssertEqual(library.kind, .package)
        XCTAssertEqual(library.size, 1000)
        XCTAssertEqual(library.children, [])
    }

    func testDeepFoldersKeepTheirSizeButNotTheirChildren() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/a/b/c/file", size: 40)

        let map = await build(fileSystem, detailDepth: 2)

        let folderB = try child(try child(map.root, "a"), "b")
        XCTAssertEqual(folderB.size, 40)
        XCTAssertEqual(folderB.children, [], "opened later by building the map from that folder")
        XCTAssertTrue(folderB.canOpen)
    }

    func testProtectedPathsAreMarkedReadOnlyAndIgnoredPathsLeftOut() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Keychains/login.keychain-db", size: 10)
        fileSystem.addFile("/Users/test/Downloads/keep.dmg", size: 20)
        fileSystem.addFile("/Users/test/Downloads/other.zip", size: 30)
        let ignore = IgnoreList(paths: [URL(filePath: "/Users/test/Downloads/keep.dmg")])

        let map = await build(fileSystem, ignore: ignore)

        XCTAssertTrue(try child(map.root, "Library").isProtected, "folders protected as a whole are read-only")
        XCTAssertTrue(try child(map.root, "Downloads").isProtected)
        XCTAssertFalse(try child(try child(map.root, "Downloads"), "other.zip").isProtected)
        XCTAssertEqual(try child(map.root, "Downloads").children.map(\.name), ["other.zip"])
    }

    func testSymbolicLinksCountAsZeroAndUnreadableFoldersWarn() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addSymbolicLink("/Users/test/link")
        fileSystem.addUnreadableDirectory("/Users/test/Secret")
        fileSystem.addFile("/Users/test/a", size: 5)

        let map = await build(fileSystem)

        XCTAssertEqual(map.root.size, 5)
        XCTAssertEqual(map.root.children.map(\.name), ["a"])
        XCTAssertEqual(map.warnings.count, 1)
        XCTAssertTrue(map.warnings[0].contains("/Users/test/Secret"), map.warnings[0])
    }

    func testAMissingRootGivesAnEmptyMapWithAWarning() async {
        let map = await build(MockFileStore(), root: "/Volumes/Gone")
        XCTAssertEqual(map.root.size, 0)
        XCTAssertEqual(map.root.children, [])
        XCTAssertEqual(map.warnings.count, 1)
    }

    /// The startup disk holds other volumes under /Volumes and the APFS data volume under
    /// /System/Volumes (firmlinked to /Users…); walking them would count space twice.
    func testTheStartupDiskSkipsOtherVolumesAndFirmlinkedData() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/a", size: 10)
        fileSystem.addFile("/System/Volumes/Data/Users/test/a", size: 10)
        fileSystem.addFile("/Volumes/External/big", size: 1000)
        fileSystem.addFile("/Applications/App.app/Contents/x", size: 5)

        let startup = await build(fileSystem, root: "/")
        let external = await build(fileSystem, root: "/Volumes/External")

        XCTAssertEqual(startup.root.size, 15)
        XCTAssertNil(startup.root.children.first { $0.name == "Volumes" })
        XCTAssertEqual(external.root.size, 1000)
    }

    /// Simulator runtimes are disks mounted inside ordinary folders: their image file is already
    /// counted where it lies, so walking into them would count the space twice.
    func testAMountedDiskInsideAFolderIsLeftOut() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Library/own", size: 5)
        fileSystem.addVolume("/Library/Developer/Image")
        fileSystem.addFile("/Library/Developer/Image/runtime", size: 1000)

        let map = await build(fileSystem, root: "/Library")

        XCTAssertEqual(map.root.size, 5)
        XCTAssertEqual(map.root.children.map(\.name), ["own"])
        XCTAssertEqual(map.warnings, [], "another disk is not a missing part of this folder")
    }

    func testAMountedDiskChosenAsTheRootIsMeasured() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addVolume("/Library/Developer/Image")
        fileSystem.addFile("/Library/Developer/Image/runtime", size: 1000)
        fileSystem.addVolume("/Library/Developer/Image/inner")
        fileSystem.addFile("/Library/Developer/Image/inner/file", size: 30)

        let map = await build(fileSystem, root: "/Library/Developer/Image")

        XCTAssertEqual(map.root.size, 1000, "the chosen disk, without the disks mounted inside it")
        XCTAssertEqual(map.root.children.map(\.name), ["runtime"])
    }
}
