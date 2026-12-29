// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import MacGlanzSystem
import XCTest

/// Links and the `/tmp` and `/var` aliases, which only a real disk has: a tree of its own in a
/// temporary folder. The expected lines are those of the code before the walks were made faster.
final class PinnedLinksTests: XCTestCase {
    /// The tree is a home folder with personal data, links into it and a link to the home itself.
    private func makeTree(in parent: String) throws -> String {
        let files = FileManager.default
        let top = parent + "/mg-pinned-" + UUID().uuidString
        for path in [
            "home/Library/Keychains/key", "home/Library/Containers/com.apple.mail/data", "home/.ssh/id",
            "home/Library/Caches/app/blob", "home/free/file", "home/Kept/file"
        ] {
            let file = top + "/" + path
            try files.createDirectory(atPath: (file as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            XCTAssertTrue(files.createFile(atPath: file, contents: Data(repeating: 1, count: 4096)))
        }
        for (link, target) in [("home/keys", "Library/Keychains"), ("home/free/ssh", "../.ssh"), ("via", "home")] {
            try files.createSymbolicLink(atPath: top + "/" + link, withDestinationPath: target)
        }
        return top
    }

    private func dump(root: String, top: String, ignored: String) async -> [String] {
        let fileSystem = FileManagerFileSystem()
        let home = URL(filePath: top + "/home", directoryHint: .isDirectory)
        let rootURL = URL(filePath: root, directoryHint: .isDirectory)
        let ignore = IgnoreList(paths: [URL(filePath: ignored)])
        let short = { (path: String) in
            PathMath.normalized(path).replacingOccurrences(of: "/private" + top, with: "$P")
                .replacingOccurrences(of: top, with: "$T")
        }
        let map = await SpaceMapBuilder(fileSystem: fileSystem, ignore: ignore, homeDirectory: home)
            .build(root: rootURL)
        func lines(_ node: SpaceNode) -> [String] {
            let line = "map \(short(node.path.path(percentEncoded: false))) \(node.size) \(node.isProtected ? "protected" : "free")"
            return [line] + node.children.sorted { $0.id < $1.id }.flatMap(lines)
        }
        let snapshot = await DiskSnapshotBuilder(fileSystem: fileSystem, ignore: ignore)
            .capture(root: rootURL, takenAt: .now)
        let scanner = LargeOldFilesScanner(
            fileSystem: fileSystem, index: DiskIndex(fileSystem: fileSystem), roots: [rootURL], ignore: ignore,
            homeDirectory: home
        )
        let report = await scanner.scan(ScanContext(minSize: 1)) { _ in }
        return lines(map.root)
            + snapshot.entries.map { "snapshot \(short($0.path)) \($0.size)" }
            + report.items.map { "large \(short($0.path.path(percentEncoded: false))) \($0.size)" }.sorted()
    }

    private func check(_ parent: String, _ expected: [String: [String]], file: StaticString = #filePath, line: UInt = #line) async throws {
        let top = try makeTree(in: parent)
        defer { try? FileManager.default.removeItem(atPath: top) }
        let written = PathMath.path(of: URL(filePath: top))
        let other = written.hasPrefix("/private") ? String(written.dropFirst("/private".count)) : "/private" + written
        for (name, root) in [
            ("written", written + "/home"), ("other", other + "/home"), ("link", written + "/via"),
            ("below a link", written + "/via/Library")
        ] {
            let found = await dump(root: root, top: written, ignored: written + "/home/kept")
            XCTAssertEqual(found, expected[name], name, file: file, line: line)
        }
    }

    func testUnderTheVarAlias() async throws {
        try await check(PathMath.normalized(FileManager.default.temporaryDirectory.path(percentEncoded: false)), PinnedLinks.expected)
    }

    func testUnderTheTmpAlias() async throws {
        try await check("/tmp", PinnedLinks.expected)
    }
}

enum PinnedLinks {
    static let expected: [String: [String]] = [
        "written": [
            "map $T/home 20480 protected", "map $P/home/.ssh 4096 protected", "map $P/home/.ssh/id 4096 protected",
            "map $P/home/Library 12288 protected", "map $P/home/Library/Caches 4096 protected",
            "map $P/home/Library/Caches/app 4096 free", "map $P/home/Library/Caches/app/blob 4096 free",
            "map $P/home/Library/Containers 4096 protected", "map $P/home/Library/Containers/com.apple.mail 4096 protected",
            "map $P/home/Library/Containers/com.apple.mail/data 4096 protected",
            "map $P/home/Library/Keychains 4096 protected", "map $P/home/Library/Keychains/key 4096 protected",
            "map $P/home/free 4096 free", "map $P/home/free/file 4096 free", "snapshot $T/home/.ssh/id 4096",
            "snapshot $T/home/Library/Caches/app/blob 4096", "snapshot $T/home/Library/Containers/com.apple.mail/data 4096",
            "snapshot $T/home/Library/Keychains/key 4096", "snapshot $T/home/free/file 4096",
            "large $P/home/Library/Caches/app/blob 4096", "large $P/home/free/file 4096"
        ],
        "other": [
            "map $P/home 20480 protected", "map $P/home/.ssh 4096 protected", "map $P/home/.ssh/id 4096 protected",
            "map $P/home/Library 12288 protected", "map $P/home/Library/Caches 4096 protected",
            "map $P/home/Library/Caches/app 4096 free", "map $P/home/Library/Caches/app/blob 4096 free",
            "map $P/home/Library/Containers 4096 protected", "map $P/home/Library/Containers/com.apple.mail 4096 protected",
            "map $P/home/Library/Containers/com.apple.mail/data 4096 protected",
            "map $P/home/Library/Keychains 4096 protected", "map $P/home/Library/Keychains/key 4096 protected",
            "map $P/home/free 4096 free", "map $P/home/free/file 4096 free", "snapshot $T/home/.ssh/id 4096",
            "snapshot $T/home/Library/Caches/app/blob 4096", "snapshot $T/home/Library/Containers/com.apple.mail/data 4096",
            "snapshot $T/home/Library/Keychains/key 4096", "snapshot $T/home/free/file 4096",
            "large $P/home/Library/Caches/app/blob 4096", "large $P/home/free/file 4096"
        ],
        "link": [
            "map $T/via 0 protected"
        ],
        "below a link": [
            "map $T/via/Library 12288 protected", "map $P/home/Library/Caches 4096 protected",
            "map $P/home/Library/Caches/app 4096 free", "map $P/home/Library/Caches/app/blob 4096 free",
            "map $P/home/Library/Containers 4096 protected", "map $P/home/Library/Containers/com.apple.mail 4096 protected",
            "map $P/home/Library/Containers/com.apple.mail/data 4096 protected",
            "map $P/home/Library/Keychains 4096 protected", "map $P/home/Library/Keychains/key 4096 protected",
            "snapshot $T/home/Library/Caches/app/blob 4096", "snapshot $T/home/Library/Containers/com.apple.mail/data 4096",
            "snapshot $T/home/Library/Keychains/key 4096", "large $P/home/Library/Caches/app/blob 4096"
        ]
    ]
}
