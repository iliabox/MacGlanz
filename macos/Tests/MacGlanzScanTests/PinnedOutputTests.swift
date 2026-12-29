// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import TestingUtilities
import XCTest

/// The whole output of the walks on one tree, in order: taken from the code as it was before the
/// walks were made faster, so that speed can never change an answer.
final class PinnedOutputTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    private func tree() -> MockFileStore {
        let fileSystem = MockFileStore()
        for folder in [
            "/Users", "/Users/test", "/Users/test/Library", "/Users/test/Library/Keychains", "/Users/test/Library/Caches",
            "/Users/test/Library/Caches/app", "/Users/test/Docs", "/Users/test/Docs/sub", "/Users/test/Docs/A.app",
            "/Users/test/.Trash", "/Users/test/Kept", "/Users/test/empty"
        ] {
            fileSystem.addDirectory(folder)
        }
        for (path, size) in [
            ("Library/Keychains/key", 30), ("Library/Caches/app/a", 20), ("Library/Caches/app/b", 20), ("Docs/z", 20),
            ("Docs/c", 20), ("Docs/sub/d", 20), ("Docs/A.app/inside", 70), ("Docs/zero", 0), (".Trash/old", 50),
            ("Kept/k", 60), ("one", 20), ("two", 10), ("three", 5)
        ] {
            fileSystem.addFile("/Users/test/" + path, size: Int64(size))
        }
        fileSystem.addSymbolicLink("/Users/test/link")
        fileSystem.addSymbolicLink("/Users/test/Docs/link")
        fileSystem.addUnreadableDirectory("/Users/test/Docs/locked")
        fileSystem.addVolume("/Users/test/Docs/disk")
        fileSystem.addFile("/Users/test/Docs/disk/big", size: 900)
        return fileSystem
    }

    private let ignore = IgnoreList(paths: [URL(filePath: "/Users/test/KEPT")])

    private func lines(_ node: SpaceNode) -> [String] {
        let path = PathMath.normalized(node.path.path(percentEncoded: false))
        let line = "\(path) \(node.size) \(node.kind) \(node.isProtected ? "protected" : "free")"
        return [line] + node.children.flatMap(lines)
    }

    func testTheSpaceMapTree() async {
        let map = await SpaceMapBuilder(
            fileSystem: tree(), ignore: ignore, homeDirectory: home, maxChildren: 3, detailDepth: 3
        ).build(root: home)

        XCTAssertEqual(lines(map.root), PinnedOutput.map)
        XCTAssertEqual(map.warnings.map { String($0.prefix { $0 != ":" }) }, PinnedOutput.warnings)
    }

    func testTheSnapshotWithAndWithoutACut() async {
        for (cut, expected) in [(100, PinnedOutput.snapshot), (6, PinnedOutput.largestSix)] {
            let snapshot = await DiskSnapshotBuilder(fileSystem: tree(), ignore: ignore, maxEntries: cut)
                .capture(root: home, takenAt: .now)

            XCTAssertEqual(snapshot.entries.map { "\($0.path) \($0.size)" }, expected)
        }
    }

    func testTheLargeFilesAndSizes() async {
        let fileSystem = tree()
        let index = DiskIndex(fileSystem: fileSystem)
        let scanner = LargeOldFilesScanner(
            fileSystem: fileSystem, index: index, roots: [home], ignore: ignore, homeDirectory: home
        )

        let report = await scanner.scan(ScanContext(minSize: 1)) { _ in }

        XCTAssertEqual(report.items.map { "\($0.path.path(percentEncoded: false)) \($0.size)" }, PinnedOutput.large)
        XCTAssertEqual(report.warnings.count, 1)
        XCTAssertEqual(index.measure(of: home).bytes, 345)
        XCTAssertEqual(index.measure(of: home, excluding: [home.appending(component: "Docs")]).bytes, 215)
    }

    func testTheTemporaryFiles() async throws {
        let rule = try PathRule(
            id: "tmp.test", summary: "Test", safety: .safe, rootPath: "~/Docs", pattern: "**", homeDirectory: home
        )
        let scanner = TmpScanner(
            fileSystem: tree(), rules: RuleSet(rules: [rule]), ignore: ignore, homeDirectory: home,
            checker: StubOpenFileChecker(paths: ["/Users/test/Docs/c"])
        )

        let report = await scanner.scan(ScanContext()) { _ in }

        XCTAssertEqual(
            report.items.map { "\($0.path.path(percentEncoded: false)) \($0.size) \(String(describing: $0.skipReason))" },
            PinnedOutput.temporary
        )
    }
}

enum PinnedOutput {
    static let map: [String] = [
        "/Users/test 285 directory protected", "/Users/test/Docs 130 directory free",
        "/Users/test/Docs/A.app 70 package free", "/Users/test/Docs/c 20 file free",
        "/Users/test/Docs/sub 20 directory free", "/Users/test/Docs/sub/d 20 file free",
        "/Users/test/Docs/… 20 others(count: 1) protected", "/Users/test/Library 70 directory protected",
        "/Users/test/Library/Caches 40 directory protected", "/Users/test/Library/Caches/app 40 directory free",
        "/Users/test/Library/Keychains 30 directory protected", "/Users/test/Library/Keychains/key 30 file protected",
        "/Users/test/.Trash 50 directory free", "/Users/test/.Trash/old 50 file free",
        "/Users/test/… 35 others(count: 3) protected"
    ]
    static let warnings: [String] = [
        "Could not read /Users/test/Docs/locked"
    ]
    static let snapshot: [String] = [
        "/Users/test/.Trash/old 50", "/Users/test/Docs/A.app/inside 70", "/Users/test/Docs/c 20",
        "/Users/test/Docs/disk/big 900", "/Users/test/Docs/sub/d 20", "/Users/test/Docs/z 20",
        "/Users/test/Library/Caches/app/a 20", "/Users/test/Library/Caches/app/b 20",
        "/Users/test/Library/Keychains/key 30", "/Users/test/one 20", "/Users/test/three 5", "/Users/test/two 10"
    ]
    static let largestSix: [String] = [
        "/Users/test/.Trash/old 50", "/Users/test/Docs/A.app/inside 70", "/Users/test/Docs/c 20",
        "/Users/test/Docs/disk/big 900", "/Users/test/Docs/sub/d 20", "/Users/test/Library/Keychains/key 30"
    ]
    static let large: [String] = [
        "/Users/test/Docs/A.app 70", "/Users/test/Docs/c 20", "/Users/test/Docs/disk/big 900", "/Users/test/Docs/sub/d 20",
        "/Users/test/Docs/z 20", "/Users/test/Library/Caches/app/a 20", "/Users/test/Library/Caches/app/b 20",
        "/Users/test/one 20", "/Users/test/three 5", "/Users/test/two 10"
    ]
    static let temporary: [String] = [
        "/Users/test/Docs/A.app/inside 70 nil", "/Users/test/Docs/c 20 Optional(MacGlanzCore.SkipReason.inUse)",
        "/Users/test/Docs/disk/big 900 nil", "/Users/test/Docs/sub/d 20 nil", "/Users/test/Docs/z 20 nil"
    ]
}
