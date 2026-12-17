// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// What the `scan` tool returns: the totals of everything found, but only the largest items. A full
/// scan finds tens of thousands of temporary files, more than an agent can read.
struct ScanAnswer: Encodable {
    struct Category: Encodable {
        let category: String
        let itemCount: Int
        let totalBytes: Int64
    }

    let module: String
    let startedAt: Date
    let finishedAt: Date
    let itemCount: Int
    let totalBytes: Int64
    /// Largest first.
    let categories: [Category]
    /// Largest first, at most the limit.
    let items: [ScanItem]
    let warnings: [String]

    /// `report.items` are sorted largest first (`ScanEngine.merge`).
    init(_ report: ScanReport, limit: Int) {
        module = report.module
        startedAt = report.startedAt
        finishedAt = report.finishedAt
        itemCount = report.items.count
        totalBytes = report.totalBytes
        categories = Dictionary(grouping: report.items, by: \.category)
            .map { Category(category: $0.rawValue, itemCount: $1.count, totalBytes: $1.reduce(0) { $0 + $1.size }) }
            .sorted { ($0.totalBytes, $1.category) > ($1.totalBytes, $0.category) }
        items = Array(report.items.prefix(limit))
        let left = report.items.count - items.count
        warnings = report.warnings + (left > 0
            ? ["Only the \(items.count) largest of \(report.items.count) items are listed; the totals count all of them. "
                + "Narrow modules or roots, or set minSize, to see others."]
            : [])
    }
}
