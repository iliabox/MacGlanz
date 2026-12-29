// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import TestingUtilities
import XCTest

/// What every walk answers about protected and ignored places (REQ-SAF-02/03), deep below the
/// root, where a walk has the most reason to take a short cut.
final class WalkSafetyTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    private static let protected = [
        "/System/Library/deep/file", "/usr/lib/deep/file", "/etc/deep/file",
        "/Library/Apple/deep/file", "/Users/test/Library/Keychains/deep/file",
        "/Users/test/LIBRARY/messages/deep/file", "/Users/test/Library/Mail/deep/file",
        "/Users/test/Library/Calendars/deep/file", "/Users/test/Library/Mobile Documents/deep/file",
        "/Users/test/Library/Application Support/AddressBook/deep/file",
        "/Users/test/Library/Containers/com.apple.mail/deep/file",
        "/Users/test/Library/Group Containers/group.com.apple.notes/deep/file",
        "/Users/test/.ssh/deep/file", "/Users/test/.gnupg/deep/file"
    ]

    private static let free = [
        "/usrdata/deep/file", "/Library/Caches/app/file",
        "/Users/test/Library/Caches/com.apple.Safari/file", "/Users/test/Library/Containers/com.example/deep/file",
        "/Users/test/Library/Containers/com.applesauce/deep/file", "/Users/test/.ssh-old/deep/file",
        "/Users/test/Documents/deep/file", "/Users/test/Projects/App/System/deep/file",
        "/Users/test/Projects/App/usr/deep/file"
    ]

    /// Protected only as a whole.
    private static let wholeFolders = [
        "/Applications", "/Library", "/Users", "/Users/test", "/Users/test/Library",
        "/Users/test/Documents", "/Users/test/Library/Caches", "/Users/test/Library/Application Support"
    ]

    private func tree(size: Int64) -> MockFileStore {
        let fileSystem = MockFileStore()
        for (offset, path) in (Self.protected + Self.free).enumerated() {
            addFolders(of: path, to: fileSystem)
            fileSystem.addFile(path, size: size + Int64(offset))
        }
        addFolders(of: "/Applications/x", to: fileSystem)
        fileSystem.addFile("/Applications/note", size: 1)
        return fileSystem
    }

    private func addFolders(of path: String, to fileSystem: MockFileStore) {
        var folder = ""
        for component in path.split(separator: "/").dropLast() {
            folder += "/" + component
            fileSystem.addDirectory(folder)
        }
    }

    private func flattened(_ node: SpaceNode) -> [String: Bool] {
        var result = [node.path.path(percentEncoded: false): node.isProtected]
        for child in node.children {
            result.merge(flattened(child)) { first, _ in first }
        }
        return result.reduce(into: [:]) { $0[PathMath.normalized($1.key)] = $1.value }
    }

    private func map(root: String, ignore: IgnoreList = IgnoreList()) async -> [String: Bool] {
        let builder = SpaceMapBuilder(
            fileSystem: tree(size: 1), ignore: ignore, homeDirectory: home, maxChildren: 100, detailDepth: 20
        )
        return flattened(await builder.build(root: URL(filePath: root, directoryHint: .isDirectory)).root)
    }

    func testTheSpaceMapMarksProtectedPlacesAtEveryDepth() async {
        let marked = await map(root: "/")

        for path in Self.protected + Self.wholeFolders {
            XCTAssertEqual(marked[path], true, path)
        }
        for path in Self.free {
            XCTAssertEqual(marked[path], false, path)
        }
    }

    func testAnIgnoredPathIsLeftOutOfTheMapAndTheSnapshotWhateverItsCase() async {
        let ignore = IgnoreList(paths: [URL(filePath: "/Users/test/library/caches/COM.APPLE.safari")])
        let skipped = "/Users/test/Library/Caches/com.apple.Safari/file"

        let marked = await map(root: "/Users/test", ignore: ignore)
        let snapshot = await DiskSnapshotBuilder(fileSystem: tree(size: 1), ignore: ignore).capture(root: home, takenAt: .now)

        XCTAssertNil(marked[skipped])
        XCTAssertFalse(snapshot.entries.contains { $0.path == skipped })
        let expected = (Self.protected + Self.free).filter { $0.hasPrefix("/Users/test/") && $0 != skipped }
        XCTAssertEqual(snapshot.entries.map(\.path), expected.sorted())
    }

    func testLargeFilesAreNeverReportedFromProtectedIgnoredExcludedOrTrashedPlaces() async {
        let fileSystem = tree(size: 200_000_000)
        for path in ["/Users/test/.Trash/old/file", "/Users/test/Skip/deep/file", "/Users/test/Kept/deep/file"] {
            addFolders(of: path, to: fileSystem)
            fileSystem.addFile(path, size: 200_000_000)
        }
        let scanner = LargeOldFilesScanner(
            fileSystem: fileSystem, index: DiskIndex(fileSystem: fileSystem), roots: [URL(filePath: "/")],
            excluding: [URL(filePath: "/Users/test/Skip", directoryHint: .isDirectory)],
            ignore: IgnoreList(paths: [URL(filePath: "/Users/test/KEPT")]), homeDirectory: home
        )

        let report = await scanner.scan(ScanContext()) { _ in }

        XCTAssertEqual(Set(report.items.map { $0.path.path(percentEncoded: false) }), Set(Self.free))
    }
}
