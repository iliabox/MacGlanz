// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import XCTest
@testable import MacGlanzUI

/// SPEC-005 REQ-STO-01: the treemap. Each box's area is its share of the size, boxes fill the
/// rectangle without overlapping, and they stay close to square so they can be read and clicked.
final class TreemapLayoutTests: XCTestCase {
    private let bounds = CGRect(x: 10, y: 20, width: 600, height: 400)

    private func area(_ rect: CGRect) -> Double { Double(rect.width * rect.height) }

    func testAreasAreProportionalAndFillTheRectangle() {
        let tiles = TreemapLayout.tiles(for: [("a", 600), ("b", 300), ("c", 100)], in: bounds)

        XCTAssertEqual(tiles.map(\.id), ["a", "b", "c"])
        let total = area(bounds)
        XCTAssertEqual(area(tiles[0].rect) / total, 0.6, accuracy: 0.001)
        XCTAssertEqual(area(tiles[1].rect) / total, 0.3, accuracy: 0.001)
        XCTAssertEqual(area(tiles[2].rect) / total, 0.1, accuracy: 0.001)
        XCTAssertEqual(tiles.reduce(0) { $0 + area($1.rect) }, total, accuracy: 0.01)
    }

    func testTilesStayInsideAndNeverOverlap() {
        let sizes: [(String, Int64)] = (1...25).map { ("n\($0)", Int64($0 * $0)) }
        let tiles = TreemapLayout.tiles(for: sizes, in: bounds)

        XCTAssertEqual(tiles.count, 25)
        for tile in tiles {
            XCTAssertTrue(bounds.insetBy(dx: -0.001, dy: -0.001).contains(tile.rect), "\(tile.id) \(tile.rect)")
        }
        for (index, tile) in tiles.enumerated() {
            for other in tiles[(index + 1)...] {
                let overlap = tile.rect.intersection(other.rect)
                XCTAssertTrue(overlap.isNull || area(overlap) < 0.01, "\(tile.id) overlaps \(other.id)")
            }
        }
    }

    func testEqualSizesGiveNearlySquareBoxes() {
        let tiles = TreemapLayout.tiles(for: (1...16).map { ("n\($0)", 10) }, in: CGRect(x: 0, y: 0, width: 400, height: 400))
        for tile in tiles {
            let ratio = max(tile.rect.width / tile.rect.height, tile.rect.height / tile.rect.width)
            XCTAssertLessThanOrEqual(ratio, 2, "\(tile.id) \(tile.rect)")
        }
    }

    func testZeroSizesAndEmptyInputsGiveNoTiles() {
        XCTAssertEqual(TreemapLayout.tiles(for: [], in: bounds).count, 0)
        XCTAssertEqual(TreemapLayout.tiles(for: [("a", 0)], in: bounds).count, 0)
        XCTAssertEqual(TreemapLayout.tiles(for: [("a", 5), ("b", 0)], in: bounds).map(\.id), ["a"])
        XCTAssertEqual(TreemapLayout.tiles(for: [("a", 5)], in: .zero).count, 0)
    }

    func testOneItemFillsEverything() {
        XCTAssertEqual(TreemapLayout.tiles(for: [("a", 5)], in: bounds).first?.rect, bounds)
    }
}
