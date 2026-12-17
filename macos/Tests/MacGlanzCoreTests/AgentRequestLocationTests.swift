// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// SPEC-016 §5: the person who approves an agent's plan sees every place it touches.
final class AgentRequestLocationTests: XCTestCase {
    private let home = URL(filePath: "/Users/me", directoryHint: .isDirectory)

    private func places(_ items: [(String, Int64)]) -> [AgentRequestLocation] {
        AgentRequestLocation.places(
            of: items.map { (URL(filePath: $0.0), $0.1) }, homeDirectory: home
        )
    }

    func testItemsAreGroupedByFolderAndASingleOneKeepsItsPath() {
        XCTAssertEqual(
            places([
                ("/Users/me/Library/Caches/com.example/a", 10), ("/Users/me/Library/Caches/com.example/b/c", 20),
                ("/Users/me/Library/Caches/com.other/deep/file", 5), ("/private/tmp/build/x", 1), ("/private/tmp/build/y", 1)
            ]),
            [
                AgentRequestLocation(path: "~/Library/Caches/com.example", itemCount: 2, totalBytes: 30),
                AgentRequestLocation(path: "~/Library/Caches/com.other/deep/file", itemCount: 1, totalBytes: 5),
                AgentRequestLocation(path: "/private/tmp/build", itemCount: 2, totalBytes: 2)
            ]
        )
    }

    func testASmallPersonalFileIsNotHiddenAmongLargeCaches() {
        let caches = (0..<50).map { ("/Users/me/Library/Caches/app\($0)/data", Int64(1_000_000)) }

        let result = places(caches + [("/Users/me/Documents/thesis.txt", 1)])

        XCTAssertEqual(result.first, AgentRequestLocation(path: "~/Documents/thesis.txt", itemCount: 1, totalBytes: 1))
        XCTAssertEqual(result.reduce(0) { $0 + $1.itemCount }, 51, "the places cover the whole plan")
    }

    func testPersonalFilesSideBySideAreListedOneByOne() {
        XCTAssertEqual(
            places([("/Users/me/Downloads/a.zip", 1), ("/Users/me/Downloads/b.zip", 2)]).map(\.path),
            ["~/Downloads/b.zip", "~/Downloads/a.zip"]
        )
    }

    func testNoItemsHaveNoPlaces() {
        XCTAssertEqual(places([]), [])
    }
}
