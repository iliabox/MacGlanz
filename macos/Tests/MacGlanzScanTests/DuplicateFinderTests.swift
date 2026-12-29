// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import MacGlanzSystem
import Synchronization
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

    /// Makes `others` hard links of `path`: one file on disk under several names.
    private func link(_ fileSystem: MockFileStore, _ path: String, _ others: String...) {
        for other in others { fileSystem.setIdentity(other, MockFileStore.identity(forPath: path)) }
    }

    func testHardLinksToOneFileAreNotDuplicates() async {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/a", size: 10)
        fileSystem.addFile("/Users/test/b", size: 10)
        link(fileSystem, "/Users/test/a", "/Users/test/b")
        let (finder, hasher) = finder(fileSystem, hashes: ["/Users/test/a": "h", "/Users/test/b": "h"])

        let result = await finder.findDuplicates(ScanContext())

        XCTAssertEqual(result.groups, [])
        XCTAssertEqual(hasher.hashedPaths, [], "one file is not worth reading")
    }

    /// The hard-linked file is the one kept: moving one of its names would free nothing.
    func testHardLinksAndARealCopyMakeOneGroupThatFreesTheCopy() async {
        let fileSystem = MockFileStore()
        for path in ["/Users/test/a-copy", "/Users/test/b", "/Users/test/c"] { fileSystem.addFile(path, size: 10) }
        link(fileSystem, "/Users/test/b", "/Users/test/c")
        let (finder, _) = finder(fileSystem, hashes: ["/Users/test/a-copy": "h", "/Users/test/b": "h", "/Users/test/c": "h"])

        let result = await finder.findDuplicates(ScanContext())

        XCTAssertEqual(result.groups.count, 1)
        XCTAssertEqual(result.groups.first.map { PathMath.path(of: $0.original) }, "/Users/test/b")
        XCTAssertEqual(result.groups.first?.copies.map(PathMath.path(of:)), ["/Users/test/a-copy"])
        XCTAssertEqual(result.groups.first?.reclaimableBytes, 10)
    }

    func testFilesWhoseIdentityIsUnknownAreComparedAsBefore() async {
        let base = MockFileStore()
        base.addFile("/Users/test/a", size: 10)
        base.addFile("/Users/test/b", size: 10)
        let (finder, _) = finder(IdentityFileSystem(base: base, known: false), hashes: ["/Users/test/a": "h", "/Users/test/b": "h"])

        let report = await finder.scan(ScanContext())

        XCTAssertEqual(names(report), ["/Users/test/b"])
    }

    func testIdentityIsReadOnlyForSizesThatRepeat() async {
        let base = MockFileStore()
        base.addFile("/Users/test/a", size: 10)
        base.addFile("/Users/test/b", size: 20)
        base.addFile("/Users/test/c", size: 20)
        let fileSystem = IdentityFileSystem(base: base, known: true)
        let (finder, _) = finder(fileSystem, hashes: ["/Users/test/b": "1", "/Users/test/c": "2"])

        _ = await finder.findDuplicates(ScanContext())

        XCTAssertEqual(fileSystem.asked.sorted(), ["/Users/test/b", "/Users/test/c"])
    }

    func testHardLinksOnDiskAreOneFile() async throws {
        let root = FileManager.default.temporaryDirectory
            .appending(component: "macglanz-links-\(UUID().uuidString)", directoryHint: .isDirectory)
            .resolvingSymlinksInPath()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let original = root.appending(component: "b-original")
        try Data("same content".utf8).write(to: original)
        try FileManager.default.linkItem(at: original, to: root.appending(component: "c-link"))
        let fileSystem = FileManagerFileSystem()
        let finder = DuplicateFinder(
            fileSystem: fileSystem, hasher: SHA256Hasher(fileSystem: fileSystem), roots: [root],
            ignore: IgnoreList(), homeDirectory: root
        )

        let linksOnly = await finder.findDuplicates(ScanContext())
        try Data("same content".utf8).write(to: root.appending(component: "a-copy"))
        let withACopy = await finder.findDuplicates(ScanContext())

        XCTAssertEqual(linksOnly.groups, [])
        XCTAssertEqual(withACopy.groups.count, 1)
        XCTAssertEqual(withACopy.groups.first?.original.lastPathComponent, "b-original")
        XCTAssertEqual(withACopy.groups.first?.copies.map(\.lastPathComponent), ["a-copy"])
        XCTAssertEqual(withACopy.groups.first.map { $0.reclaimableBytes == $0.size }, true)
    }

    /// Three files of one size; `b` is a clone of `a`, `c` is a plain copy.
    private func withAClone() -> (MockFileStore, [String: String]) {
        let fileSystem = MockFileStore()
        let paths = ["/Users/test/a", "/Users/test/b", "/Users/test/c"]
        for path in paths { fileSystem.addFile(path, size: 10) }
        fileSystem.setClones(["/Users/test/a", "/Users/test/b"], id: 7)
        return (fileSystem, Dictionary(uniqueKeysWithValues: paths.map { ($0, "h") }))
    }

    func testClonesAreReadOnce() async {
        let (fileSystem, hashes) = withAClone()
        let (finder, hasher) = finder(fileSystem, hashes: hashes)

        let result = await finder.findDuplicates(ScanContext())

        XCTAssertEqual(hasher.hashedPaths.sorted(), ["/Users/test/a", "/Users/test/c"])
        XCTAssertEqual(result.groups.first?.copies.map(PathMath.path(of:)), ["/Users/test/b", "/Users/test/c"])
    }

    func testACloneOfAFileThatCannotBeReadIsReadItself() async {
        let (fileSystem, all) = withAClone()
        let (finder, hasher) = finder(fileSystem, hashes: all.filter { $0.key != "/Users/test/a" })

        let result = await finder.findDuplicates(ScanContext())

        XCTAssertEqual(hasher.hashedPaths.sorted(), ["/Users/test/a", "/Users/test/b", "/Users/test/c"])
        XCTAssertEqual(result.groups.first.map { PathMath.path(of: $0.original) }, "/Users/test/b")
        XCTAssertEqual(result.warnings.count, 1)
    }

    func testClonesAreReadWhenTheFileReadForThemChangedMeanwhile() async {
        let (fileSystem, hashes) = withAClone()
        let base = FakeHasher(hashes)
        let finder = DuplicateFinder(
            fileSystem: fileSystem, hasher: WritingHasher(base: base) { fileSystem.setClones(["/Users/test/a"], id: 8) },
            roots: [home], ignore: IgnoreList(), homeDirectory: home
        )

        _ = await finder.findDuplicates(ScanContext())

        XCTAssertEqual(base.hashedPaths.sorted(), ["/Users/test/a", "/Users/test/b", "/Users/test/c"])
    }

    /// REQ-DUP-07: what a shared file frees is what the disk says, never its size.
    func testSharedFilesPromiseOnlyWhatIsTheirOwn() async throws {
        let (fileSystem, hashes) = withAClone()
        fileSystem.setFreeableLimit("/Users/test/a", 0)
        fileSystem.setFreeableLimit("/Users/test/b", 4)
        fileSystem.setFreeableLimit("/Users/test/c", 99)
        let (finder, _) = finder(fileSystem, hashes: hashes)

        let result = await finder.findDuplicates(ScanContext())
        let report = await finder.scan(ScanContext())

        let group = try XCTUnwrap(result.groups.first)
        XCTAssertEqual(group.freeableBytes(of: group.original), 0)
        XCTAssertEqual(group.copies.map(group.freeableBytes(of:)), [4, 10])
        XCTAssertEqual(group.reclaimableBytes, 14)
        XCTAssertEqual(report.items.map(\.size), [4, 10])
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

    func testFilesOfDifferentLengthsAreNotReadThoughTheyTakeTheSameSpace() async {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/a", size: 4096)
        fileSystem.addFile("/Users/test/c", size: 4096)
        fileSystem.addFile("/Users/test/d", size: 8192)
        let (finder, hasher) = finder(LengthFileSystem(base: fileSystem, lengths: ["/Users/test/a": 100]), hashes: [:])

        _ = await finder.findDuplicates(ScanContext())

        XCTAssertEqual(hasher.hashedPaths, [])
    }

    /// A big file moves the bar further than a small one, and reading one at a time answers the same.
    func testProgressFollowsTheBytesAndSerialReadingFindsTheSame() async {
        let fileSystem = MockFileStore()
        for path in ["/Users/test/a", "/Users/test/b"] { fileSystem.addFile(path, size: 100) }
        for path in ["/Users/test/c", "/Users/test/d"] { fileSystem.addFile(path, size: 900) }
        let hashes = ["/Users/test/a": "s", "/Users/test/b": "s", "/Users/test/c": "l", "/Users/test/d": "l"]
        let finder = DuplicateFinder(
            fileSystem: fileSystem, hasher: SerialHasher(base: FakeHasher(hashes)), roots: [home],
            ignore: IgnoreList(), homeDirectory: home
        )
        let seen = Mutex<[Double]>([])

        let result = await finder.findDuplicates(ScanContext()) { fraction in seen.withLock { $0.append(fraction) } }

        XCTAssertEqual(result.groups.map { PathMath.path(of: $0.original) }, ["/Users/test/c", "/Users/test/a"])
        let values = seen.withLock { $0 }
        XCTAssertEqual(values, values.sorted())
        XCTAssertEqual(values.last, 1)
        XCTAssertEqual(values.dropFirst(4).first ?? 0, 0.1 + 0.9 * 100 / 2000, accuracy: 0.0001)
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

/// Records which identities are asked for; with `known` off, the file system cannot tell any.
private final class IdentityFileSystem: FileSystemProviding {
    private let base: MockFileStore
    private let known: Bool
    private let questions = Mutex<[String]>([])

    init(base: MockFileStore, known: Bool) {
        self.base = base
        self.known = known
    }

    var asked: [String] { questions.withLock { $0 } }

    func attributes(of url: URL) throws -> FileAttributes { try base.attributes(of: url) }
    func contentsOfDirectory(at url: URL) throws -> [URL] { try base.contentsOfDirectory(at: url) }
    func data(contentsOf url: URL) throws -> Data { try base.data(contentsOf: url) }
    func readChunks(of url: URL, size: Int, _ body: (Data) throws -> Void) throws {
        try base.readChunks(of: url, size: size, body)
    }
    func identity(of url: URL) throws -> FileIdentity? {
        questions.withLock { $0.append(PathMath.path(of: url)) }
        return known ? try base.identity(of: url) : nil
    }
}

/// Gives chosen files a length of their own, shorter than the blocks they take.
private struct LengthFileSystem: FileSystemProviding {
    let base: MockFileStore
    let lengths: [String: Int64]

    func attributes(of url: URL) throws -> FileAttributes {
        let found = try base.attributes(of: url)
        guard let length = lengths[PathMath.path(of: url)] else { return found }
        return FileAttributes(kind: found.kind, size: found.size, logicalSize: length)
    }

    func contentsOfDirectory(at url: URL) throws -> [URL] { try base.contentsOfDirectory(at: url) }
    func data(contentsOf url: URL) throws -> Data { try base.data(contentsOf: url) }
    func readChunks(of url: URL, size: Int, _ body: (Data) throws -> Void) throws {
        try base.readChunks(of: url, size: size, body)
    }
    func identity(of url: URL) throws -> FileIdentity? { try base.identity(of: url) }
}

private struct SerialHasher: Hashing {
    let base: FakeHasher

    func hash(_ url: URL) throws -> String { try base.hash(url) }
    func readsSeveralAtOnce(under url: URL) -> Bool { false }
}

/// Runs `write` after each file it hashes, as another program could.
private struct WritingHasher: Hashing {
    let base: FakeHasher
    let write: @Sendable () -> Void

    func hash(_ url: URL) throws -> String {
        defer { write() }
        return try base.hash(url)
    }
}
