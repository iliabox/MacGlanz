// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics

/// Widths of the storage bar segments (SPEC-005 REQ-STO-06): a pure function.
enum StorageBarLayout {
    struct Piece {
        let segment: StorageSegment
        let width: CGFloat
    }

    static let gap: CGFloat = 2
    /// The narrowest fill worth drawing.
    private static let minimumWidth: CGFloat = 1

    /// The segments wide enough to see, in order. A narrower one would leave only an empty gap, so
    /// it is not drawn (the legend still lists it); its bytes are drawn with "Other".
    static func pieces(_ segments: [StorageSegment], capacity: Int64, width: CGFloat) -> [Piece] {
        guard capacity > 0 else { return [] }
        let denominator = CGFloat(max(capacity, segments.reduce(0) { $0 + $1.size }))
        let share = { (size: Int64) in width * CGFloat(size) / denominator }
        let isVisible = { (segment: StorageSegment) in share(segment.size) >= gap + minimumWidth }
        let hidden = segments.filter { !isVisible($0) && $0.id != StorageSegment.otherID }.reduce(0) { $0 + $1.size }
        return segments.compactMap { segment in
            let size = segment.id == StorageSegment.otherID ? segment.size + hidden : segment.size
            let fill = share(size) - gap
            return fill >= minimumWidth ? Piece(segment: segment, width: fill) : nil
        }
    }
}
