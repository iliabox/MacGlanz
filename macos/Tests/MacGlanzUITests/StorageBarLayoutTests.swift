// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI
import XCTest
@testable import MacGlanzUI

/// SPEC-005 REQ-STO-06: the storage bar draws only what can be seen.
final class StorageBarLayoutTests: XCTestCase {
    private func segment(_ id: String, _ size: Int64) -> StorageSegment {
        StorageSegment(id: id, title: id, size: size, color: .gray)
    }

    func testSegmentsTooSmallToSeeTakeNoRoomInTheBar() {
        let pieces = StorageBarLayout.pieces(
            [segment("apps", 500), segment("desktop", 1), segment("movies", 0), segment("music", 200)],
            capacity: 1000, width: 1000
        )

        XCTAssertEqual(pieces.map(\.segment.id), ["apps", "music"])
        XCTAssertEqual(pieces.map(\.width), [498, 198], "each takes its share, less the 2 pt gap")
    }

    func testTheBytesOfHiddenSegmentsAreDrawnWithOther() {
        let pieces = StorageBarLayout.pieces(
            [segment("apps", 500), segment("desktop", 2), segment("documents", 1), segment("other", 97)],
            capacity: 1000, width: 1000
        )

        XCTAssertEqual(pieces.map(\.segment.id), ["apps", "other"])
        XCTAssertEqual(pieces.last?.width, 98, "97 of its own and 3 hidden, less the gap")
    }

    func testCategoriesAddingUpToMoreThanTheDiskStayInsideTheBar() {
        // Cloned files are counted once for every copy.
        let pieces = StorageBarLayout.pieces([segment("apps", 900), segment("developer", 900)], capacity: 1000, width: 900)

        XCTAssertEqual(pieces.map(\.width), [448, 448])
    }

    func testAnUnknownCapacityDrawsNothing() {
        XCTAssertTrue(StorageBarLayout.pieces([segment("apps", 5)], capacity: 0, width: 100).isEmpty)
    }
}
