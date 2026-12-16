// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// SPEC-005 REQ-STO-01: Space Map nodes; an ignored item leaves the map and its folders shrink.
final class SpaceNodeTests: XCTestCase {
    private func file(_ path: String, _ size: Int64) -> SpaceNode {
        SpaceNode(path: URL(filePath: path), size: size, kind: .file, isProtected: false)
    }

    private func folder(_ path: String, _ children: [SpaceNode]) -> SpaceNode {
        SpaceNode(
            path: URL(filePath: path, directoryHint: .isDirectory), size: children.reduce(0) { $0 + $1.size },
            kind: .directory, isProtected: false, children: children
        )
    }

    func testRemovingAPathShrinksEveryFolderAboveIt() {
        let tree = folder("/u", [folder("/u/m", [file("/u/m/a", 30), file("/u/m/b", 20)]), file("/u/c", 5)])

        let pruned = tree.removing(URL(filePath: "/u/m/a"))

        XCTAssertEqual(pruned.size, 25)
        XCTAssertEqual(pruned.children.first?.size, 20)
        XCTAssertEqual(pruned.children.first?.children.map(\.name), ["b"])
    }

    func testRemovingAWholeFolderAndAnUnknownPath() {
        let tree = folder("/u", [folder("/u/m", [file("/u/m/a", 30)]), file("/u/c", 5)])
        XCTAssertEqual(tree.removing(URL(filePath: "/u/m")).children.map(\.name), ["c"])
        XCTAssertEqual(tree.removing(URL(filePath: "/elsewhere")), tree)
    }

    func testNamesIdsAndWhatCanBeOpened() {
        XCTAssertEqual(file("/u/a.txt", 1).name, "a.txt")
        XCTAssertEqual(file("/u/a.txt", 1).id, "/u/a.txt")
        XCTAssertTrue(folder("/u", []).canOpen)
        XCTAssertFalse(file("/u/a", 1).canOpen)
    }
}
