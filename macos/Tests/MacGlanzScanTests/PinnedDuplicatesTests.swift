// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import MacGlanzSystem
import XCTest

/// The whole answer of the duplicate search on real files, taken from the code as it was before the
/// search was made faster: names that differ at the start, the end or only in the middle.
final class PinnedDuplicatesTests: XCTestCase {
    private let block = 65_536

    private func content(_ length: Int, changedAt: Int? = nil) -> Data {
        var data = Data(repeating: 7, count: length)
        if let changedAt { data[changedAt] = 8 }
        return data
    }

    func testTheWholeResult() async throws {
        let files = FileManager.default
        let top = files.temporaryDirectory.appending(component: "mg-dup-\(UUID().uuidString)", directoryHint: .isDirectory)
            .resolvingSymlinksInPath()
        defer { try? files.removeItem(at: top) }
        let long = block * 4
        let contents: [String: Data] = [
            "a/one": content(long), "b/two": content(long), "c/three": content(long),
            "head": content(long, changedAt: 0), "tail": content(long, changedAt: long - 1),
            "middle": content(long, changedAt: long / 2), "d/middle-again": content(long, changedAt: long / 2),
            "short-a": content(300), "short-b": content(300), "short-c": content(300, changedAt: 1),
            "edge-a": content(block * 2), "edge-b": content(block * 2), "longer": content(long + 1),
            "Library/Mail/kept": content(5000), "free/kept": content(5000), "free/kept-too": content(5000),
            "Skip/copy": content(5000), ".Trash/copy": content(5000), "App.app/copy": content(5000),
            "empty-a": Data(), "empty-b": Data()
        ]
        for (name, data) in contents {
            let file = top.appending(path: name)
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file)
        }
        try files.linkItem(at: top.appending(path: "a/one"), to: top.appending(path: "z-link"))
        try files.createSymbolicLink(at: top.appending(path: "sym"), withDestinationURL: top.appending(path: "b/two"))

        let fileSystem = FileManagerFileSystem()
        let finder = DuplicateFinder(
            fileSystem: fileSystem, hasher: SHA256Hasher(fileSystem: fileSystem), roots: [top],
            ignore: IgnoreList(paths: [top.appending(path: "skip")]), homeDirectory: top
        )
        let result = await finder.findDuplicates(ScanContext())

        let prefix = PathMath.path(of: top)
        let name = { (url: URL) in String(PathMath.path(of: url).dropFirst(prefix.count + 1)) }
        let groups = result.groups.map {
            "\($0.hash.prefix(8)) \($0.size) \(name($0.original)) <- \($0.copies.map(name).joined(separator: ", "))"
        }
        XCTAssertEqual(groups, [
            "3637bbb9 262144 a/one <- b/two, c/three", "fe5d2be5 262144 d/middle-again <- middle",
            "51b1754e 131072 edge-a <- edge-b", "f302a3f8 8192 free/kept <- free/kept-too",
            "d677143e 4096 short-a <- short-b"
        ])
        XCTAssertEqual(result.warnings, [])
    }
}
