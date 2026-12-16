// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics

/// One box of the treemap.
public struct TreemapTile: Identifiable, Equatable, Sendable {
    public let id: String
    public let rect: CGRect
}

/// The squarified treemap layout (Bruls, Huizing, van Wijk 2000) used by the Space Map (SPEC-005 REQ-STO-01).
public enum TreemapLayout {
    /// Tiles in the order of `items`, which should be sorted largest first; zero sizes get none.
    public static func tiles(for items: [(id: String, size: Int64)], in bounds: CGRect) -> [TreemapTile] {
        let positive = items.filter { $0.size > 0 }
        let total = positive.reduce(0.0) { $0 + Double($1.size) }
        guard total > 0, bounds.width > 0, bounds.height > 0 else { return [] }
        let scale = Double(bounds.width * bounds.height) / total
        var layout = Layout(remaining: bounds)
        var row: [Cell] = []
        for item in positive {
            let cell = Cell(id: item.id, area: Double(item.size) * scale)
            if row.isEmpty || layout.worstRatio(row + [cell]) <= layout.worstRatio(row) {
                row.append(cell)
            } else {
                layout.place(row)
                row = [cell]
            }
        }
        layout.place(row)
        return layout.tiles
    }

    private struct Cell {
        let id: String
        let area: Double
    }

    private struct Layout {
        var remaining: CGRect
        var tiles: [TreemapTile] = []

        /// The side a row is laid along: the shorter side of what is left.
        private var side: Double { Double(min(remaining.width, remaining.height)) }

        /// The worst aspect ratio in the row if it were laid along `side`; lower is squarer.
        func worstRatio(_ row: [Cell]) -> Double {
            let sum = row.reduce(0) { $0 + $1.area }
            guard sum > 0, side > 0, let largest = row.map(\.area).max(), let smallest = row.map(\.area).min() else {
                return .infinity
            }
            let sideSquared = side * side
            return max(sideSquared * largest / (sum * sum), (sum * sum) / (sideSquared * smallest))
        }

        /// Lays the row as a strip along the shorter side and keeps the rest of the rectangle.
        mutating func place(_ row: [Cell]) {
            let sum = row.reduce(0) { $0 + $1.area }
            guard sum > 0 else { return }
            if remaining.width >= remaining.height {
                let width = CGFloat(sum) / remaining.height
                var top = remaining.minY
                for cell in row {
                    let height = CGFloat(cell.area) / width
                    tiles.append(TreemapTile(id: cell.id, rect: CGRect(x: remaining.minX, y: top, width: width, height: height)))
                    top += height
                }
                remaining = CGRect(
                    x: remaining.minX + width, y: remaining.minY,
                    width: max(0, remaining.width - width), height: remaining.height
                )
            } else {
                let height = CGFloat(sum) / remaining.width
                var left = remaining.minX
                for cell in row {
                    let width = CGFloat(cell.area) / height
                    tiles.append(TreemapTile(id: cell.id, rect: CGRect(x: left, y: remaining.minY, width: width, height: height)))
                    left += width
                }
                remaining = CGRect(
                    x: remaining.minX, y: remaining.minY + height,
                    width: remaining.width, height: max(0, remaining.height - height)
                )
            }
        }
    }
}
