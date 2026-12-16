// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// One row of the review table (SPEC-004 REQ-JNK-04, REQ-RUL-07): where the item is, how big
/// it is, which rule found it, and whether it will be cleaned.
public struct JunkReviewItem: Identifiable, Equatable, Sendable {
    public let id: ScanItem.ID
    public let displayPath: String
    public let size: Int64
    public let ruleID: String?
    public let ruleSummary: String?
    public let isIncluded: Bool
    /// SPEC-021: set when the scan skipped the file (in use / recently modified); such rows
    /// are listed but can never be checked.
    public let skipReason: SkipReason?
}

/// The review table: the items of one category, each of which the user can uncheck.
extension AppModel {
    /// The category's items from the last scan, largest first.
    public func reviewItems(in categoryID: JunkCategory.ID) -> [JunkReviewItem] {
        guard let category = junk.first(where: { $0.id == categoryID }) else { return [] }
        let summaries = Dictionary(
            (services?.junkRules.all ?? []).map { ($0.id, $0.summary) }, uniquingKeysWith: { first, _ in first }
        )
        return junkItems
            .filter { $0.ruleID.map(category.ruleIDs.contains) ?? false }
            .sorted { ($1.size, $0.path.path()) < ($0.size, $1.path.path()) }
            .map { item in
                JunkReviewItem(
                    id: item.id,
                    displayPath: displayPath(of: item.path),
                    size: item.size,
                    ruleID: item.ruleID,
                    ruleSummary: item.ruleID.flatMap { summaries[$0] },
                    isIncluded: isJunkItemIncluded(item.id),
                    skipReason: item.skipReason
                )
            }
    }

    public func isJunkItemIncluded(_ id: ScanItem.ID) -> Bool {
        !excludedJunkItems.contains(id)
    }

    /// Checking or unchecking an item changes what Clean moves and the sizes shown.
    /// A skipped item (SPEC-021: in use or recently modified) can never be checked again.
    public func setJunkItem(_ id: ScanItem.ID, included: Bool) {
        guard !isCleaning else { return }
        if included {
            guard junkItems.first(where: { $0.id == id })?.skipReason == nil else { return }
            excludedJunkItems.remove(id)
        } else {
            excludedJunkItems.insert(id)
        }
        recomputeJunkSizes()
    }

    private func displayPath(of url: URL) -> String {
        guard let home = services?.homeDirectory else { return PathMath.path(of: url) }
        return PathMath.abbreviatingHome(url, homeDirectory: home)
    }
}
