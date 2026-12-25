// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore

/// What the banner says after a clean (REQ-JNK-04). A clean that moved nothing is not a success,
/// and items macOS refused to move are counted apart from the ones left on purpose.
struct CleanReport: Equatable {
    let isWarning: Bool
    let text: String

    init(_ operation: CleanOperation) {
        let failed = operation.results.filter { $0.status == .failed }.count
        let movedNothing = operation.movedResults.isEmpty && operation.hasProblems
        isWarning = movedNothing
        var lines = [
            movedNothing
                ? loc("Nothing was moved to the Trash.")
                : loc("Moved to the Trash: \(operation.freedBytes.byteString)")
        ]
        if failed > 0 {
            lines.append(loc("Could not be moved: \(failed). macOS may not allow it, for example when an item belongs to another user."))
        }
        if operation.results.contains(where: { $0.status != .movedToTrash && $0.status != .failed }) {
            lines.append(loc("Some items were skipped or could not be moved."))
        }
        text = lines.joined(separator: "\n")
    }
}
