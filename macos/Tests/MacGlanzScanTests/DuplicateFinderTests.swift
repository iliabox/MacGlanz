// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import TestingUtilities
import XCTest

/// SPEC-006 on an in-memory file tree with a fake hasher (REQ-DUP-05): group by size, then by
/// content; the first path alphabetically is kept and never offered (REQ-DUP-03).
final class DuplicateFinderTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    private func finder(
        _ fileSystem: any FileSystemProviding, hashes: [String: String], roots: [String] = ["/Users/test"],
        excluding: [String] = [], ignore: IgnoreList = IgnoreList(), minSize: Int64 = 1
    ) -> (DuplicateFinder, FakeHasher) {
        let hasher = FakeHasher(hashes)
        let finder = DuplicateFinder(
            fileSystem: fileSystem, hasher: hasher,
            roots: roots.map { URL(filePath: $0, directoryHint: .isDirectory) },
            excluding: excluding.map { URL(filePath: $0, directoryHint: .isDirectory) },
            ignore: ignore, homeDirectory: home, minSize: minSize
        )
        return (finder, hasher)
    }

    private func names(_ report: ScanReport) -> [String] {
        report.items.map { PathMath.path(of: $0.path) }.sorted()
    }

    func testFindsDuplicatesByContentAndKeepsFirstAlphabetically() async {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/a.txt", size: 3)
        fileSystem.addFile("/Users/test/b.txt", size: 3)
        fileSystem.addFile("/Users/test/c.txt", size: 3)
        let (finder, _) = finder(fileSystem, hashes: ["/Users/test/a.txt": "x", "/Users/test/b.txt": "x", "/Users/test/c.txt": "y"])

        let report = await finder.scan(ScanContext())

        XCTAssertEqual(names(report), ["/Users/test/b.txt"])
        XCTAssertEqual(report.items.first?.category, .duplicates)
        XCTAssertEqual(report.items.first?.size, 3)
        XCTAssertEqual(finder.name, "duplicates")
    }

    func testGroupsListTheKeptCopyFirst() async {
        let fileSystem = MockFileStore()
        for path in ["/Users/test/z/photo.jpg", "/Users/test/a/photo.jpg", "/Users/test/m/copy.jpg"] {
            fileSystem.addFile(path, size: 500)
        }
        let (finder, _) = finder(fileSystem, hashes: [
            "/Users/test/z/photo.jpg": "p", "/Users/test/a/photo.jpg": "p", "/Users/test/m/copy.jpg": "p"
        ])

        let result = await finder.findDuplicates(ScanContext())

        XCTAssertEqual(result.groups.count, 1)
        let group = result.groups[0]
        XCTAssertEqual(PathMath.path(of: group.original), "/Users/test/a/photo.jpg")
        XCTAssertEqual(group.copies.map(PathMath.path(of:)), ["/Users/test/m/copy.jpg", "/Users/test/z/photo.jpg"])
        XCTAssertEqual(group.size, 500)
        XCTAssertEqual(group.reclaimableBytes, 1000)
    }

    func testOnlyFilesOfTheSameSizeAreHashed() async {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/a", size: 10)
        fileSystem.addFile("/Users/test/b", size: 20)
        fileSystem.addFile("/Users/test/c", size: 20)
        let (finder, hasher) = finder(fileSystem, hashes: ["/Users/test/b": "h", "/Users/test/c": "h"])

        _ = await finder.scan(ScanContext())

        XCTAssertEqual(hasher.hashedPaths.sorted(), ["/Users/test/b", "/Users/test/c"])
    }

    func testUniqueFilesProduceNoItems() async {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/a", size: 10)
        fileSystem.addFile("/Users/test/b", size: 10)
        let (finder, _) = finder(fileSystem, hashes: ["/Users/test/a": "1", "/Users/test/b": "2"])
        let report = await finder.scan(ScanContext())
        XCTAssertEqual(report.items, [])
    }

    func testMinimumSizeAndEmptyFiles() async {
        let fileSystem = MockFileStore()
        for path in ["/Users/test/s1", "/Users/test/s2"] { fileSystem.addFile(path, size: 50) }
        for path in ["/Users/test/b1", "/Users/test/b2"] { fileSystem.addFile(path, size: 5000) }
        for path in ["/Users/test/e1", "/Users/test/e2"] { fileSystem.addFile(path, size: 0) }
        let hashes = ["/Users/test/s1": "s", "/Users/test/s2": "s", "/Users/test/b1": "b", "/Users/test/b2": "b"]

        let defaults = await finder(fileSystem, hashes: hashes).0.scan(ScanContext())
        let fromThousand = await finder(fileSystem, hashes: hashes, minSize: 1000).0.scan(ScanContext())
        let fromContext = await finder(fileSystem, hashes: hashes).0.scan(ScanContext(minSize: 1000))

        XCTAssertEqual(names(defaults), ["/Users/test/b2", "/Users/test/s2"], "empty files are never duplicates")
        XCTAssertEqual(names(fromThousand), ["/Users/test/b2"])
        XCTAssertEqual(names(fromContext), ["/Users/test/b2"])
    }

    func testPackagesExcludedFoldersIgnoredPathsAndLinksAreLeftOut() async {
        let fileSystem = MockFileStore()
        let paths = [
            "/Users/test/Pictures/Photos Library.photoslibrary/originals/a.jpg", "/Users/test/Pictures/a.jpg",
            "/Users/test/Library/Caches/a.jpg", "/Users/test/Keep/a.jpg", "/Users/test/Other/a.jpg"
        ]
        for path in paths { fileSystem.addFile(path, size: 100) }
        fileSystem.addSymbolicLink("/Users/test/link.jpg")
        let ignore = IgnoreList(paths: [URL(filePath: "/Users/test/Keep")])
        let (finder, _) = finder(
            fileSystem, hashes: Dictionary(uniqueKeysWithValues: paths.map { ($0, "same") }),
            excluding: ["/Users/test/Library"], ignore: ignore
        )

        let result = await finder.findDuplicates(ScanContext())

        XCTAssertEqual(result.groups.count, 1)
        XCTAssertEqual(PathMath.path(of: result.groups[0].original), "/Users/test/Other/a.jpg")
        XCTAssertEqual(result.groups[0].copies.map(PathMath.path(of:)), ["/Users/test/Pictures/a.jpg"])
    }

    func testAProtectedCopyIsNeverOffered() async {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Mail/attachment.pdf", size: 100)
        fileSystem.addFile("/Users/test/Documents/attachment.pdf", size: 100)
        fileSystem.addFile("/Users/test/Downloads/attachment.pdf", size: 100)
        let (finder, _) = finder(fileSystem, hashes: [
            "/Users/test/Library/Mail/attachment.pdf": "m", "/Users/test/Documents/attachment.pdf": "m",
            "/Users/test/Downloads/attachment.pdf": "m"
        ])

        let report = await finder.scan(ScanContext())

        XCTAssertEqual(names(report), ["/Users/test/Downloads/attachment.pdf"])
    }

    func testUnreadableFilesWarnAndHashingGoesOn() async {
        let fileSystem = MockFileStore()
        for path in ["/Users/test/a", "/Users/test/b", "/Users/test/c"] { fileSystem.addFile(path, size: 10) }
        let (finder, _) = finder(fileSystem, hashes: ["/Users/test/a": "h", "/Users/test/c": "h"])

        let report = await finder.scan(ScanContext())

        XCTAssertEqual(names(report), ["/Users/test/c"])
        XCTAssertEqual(report.warnings.count, 1)
        XCTAssertTrue(report.warnings[0].contains("/Users/test/b"), report.warnings[0])
    }

    func testRootsFromTheContextReplaceTheDefaults() async {
        let fileSystem = MockFileStore()
        for path in ["/Volumes/USB/a", "/Volumes/USB/b", "/Users/test/a", "/Users/test/b"] { fileSystem.addFile(path, size: 10) }
        let hashes = ["/Volumes/USB/a": "u", "/Volumes/USB/b": "u", "/Users/test/a": "t", "/Users/test/b": "t"]
        let report = await finder(fileSystem, hashes: hashes).0.scan(ScanContext(roots: [URL(filePath: "/Volumes/USB")]))
        XCTAssertEqual(names(report), ["/Volumes/USB/b"])
    }

    func testAnUnreadableSubfolderAddsAWarningAndTheScanGoesOn() async {
        let fileSystem = MockFileStore()
        fileSystem.addUnreadableDirectory("/Users/test/secret")
        fileSystem.addFile("/Users/test/a", size: 10)
        fileSystem.addFile("/Users/test/b", size: 10)
        let (finder, _) = finder(fileSystem, hashes: ["/Users/test/a": "h", "/Users/test/b": "h"])

        let report = await finder.scan(ScanContext())

        XCTAssertEqual(names(report), ["/Users/test/b"])
        XCTAssertTrue(report.warnings.contains { $0.contains("/Users/test/secret") }, "\(report.warnings)")
    }

    func testASubfolderThatVanishedSinceTheListingIsSkippedSilently() async {
        let base = MockFileStore()
        base.addFile("/Users/test/a", size: 10)
        base.addFile("/Users/test/b", size: 10)
        let fileSystem = VanishingFolderFileSystem(base: base, vanishing: "/Users/test/gone")
        base.addDirectory("/Users/test/gone")
        let (finder, _) = finder(fileSystem, hashes: ["/Users/test/a": "h", "/Users/test/b": "h"])

        let report = await finder.scan(ScanContext())

        XCTAssertEqual(names(report), ["/Users/test/b"])
        XCTAssertTrue(report.warnings.isEmpty, "a vanished folder is not a warning: \(report.warnings)")
    }
}

/// A file system that lists a subfolder but reports it as gone when read (raced deletion).
private struct VanishingFolderFileSystem: FileSystemProviding {
    let base: MockFileStore
    let vanishing: String

    func attributes(of url: URL) throws -> FileAttributes {
        if PathMath.path(of: url) == vanishing { return FileAttributes(kind: .directory) }
        return try base.attributes(of: url)
    }

    func contentsOfDirectory(at url: URL) throws -> [URL] {
        if PathMath.path(of: url) == vanishing { throw MacGlanzError.notFound(url) }
        return try base.contentsOfDirectory(at: url)
    }

    func data(contentsOf url: URL) throws -> Data { try base.data(contentsOf: url) }
    func readChunks(of url: URL, size: Int, _ body: (Data) throws -> Void) throws {
        try base.readChunks(of: url, size: size, body)
    }
    func identity(of url: URL) throws -> FileIdentity? { try base.identity(of: url) }
}
