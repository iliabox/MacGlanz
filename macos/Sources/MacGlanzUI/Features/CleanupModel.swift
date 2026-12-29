// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Observation

public struct JunkReviewItem: Identifiable, Equatable, Sendable {
    public let id: ScanItem.ID
    public let displayPath: String
    /// What the item takes on disk.
    public let size: Int64
    /// What removing it is sure to free, which the totals add up.
    public let freeable: Int64
    public let ruleID: String?
    public let ruleSummary: String?
    public fileprivate(set) var isIncluded: Bool
    /// SPEC-021: set when the scan skipped the file (in use / recently modified); such rows
    /// are listed but can never be checked.
    public let skipReason: SkipReason?
}

/// System Junk (SPEC-004): what the scan found per category, what is checked and the clean.
@MainActor
@Observable
public final class CleanupModel: ItemListingFeature {
    struct Dependencies {
        let rules: RuleSet
        /// Paths inside it are shown with `~`.
        let homeDirectory: URL
    }

    public internal(set) var junk: [JunkCategory]
    public var junkSelection: Set<JunkCategory.ID>
    /// Items found by the last scan; each belongs to the category whose rules found it.
    public internal(set) var junkItems: [ScanItem] = [] {
        didSet { reviewRows = [:] }
    }
    /// The review rows of each category already opened, until the items change: the screen reads
    /// them on every redraw, and sorting and describing thousands of files takes a while.
    @ObservationIgnored private var reviewRows: [JunkCategory.ID: [JunkReviewItem]] = [:]
    /// Items the user unchecked in the review table; they stay where they are.
    public internal(set) var excludedJunkItems: Set<ScanItem.ID> = []
    private let session: CleanSession
    private let dependencies: Dependencies?

    init(session: CleanSession, junk: [JunkCategory], _ dependencies: Dependencies?) {
        self.session = session
        self.dependencies = dependencies
        self.junk = junk
        junkSelection = Set(junk.filter(\.selectedByDefault).map(\.id))
    }

    public var totalJunkSize: Int64 { junk.reduce(0) { $0 + $1.size } }

    public var selectedJunkSize: Int64 {
        junk.filter { junkSelection.contains($0.id) }.reduce(0) { $0 + $1.size }
    }

    public var allJunkSelected: Bool { junkSelection.count == junk.count }

    public func isJunkSelected(_ id: JunkCategory.ID) -> Bool { junkSelection.contains(id) }

    public func setJunk(_ id: JunkCategory.ID, selected: Bool) {
        if selected {
            junkSelection.insert(id)
        } else {
            junkSelection.remove(id)
        }
    }

    public func toggleAllJunk() {
        junkSelection = allJunkSelected ? [] : Set(junk.map(\.id))
    }

    /// The category's items from the last scan, largest first.
    public func reviewItems(in categoryID: JunkCategory.ID) -> [JunkReviewItem] {
        // Read even when the rows are known, so the screen is drawn again when the items change.
        _ = junkItems
        return (reviewRows[categoryID] ?? makeReviewRows(in: categoryID)).map { row in
            var row = row
            row.isIncluded = isJunkItemIncluded(row.id)
            return row
        }
    }

    private func makeReviewRows(in categoryID: JunkCategory.ID) -> [JunkReviewItem] {
        guard let category = junk.first(where: { $0.id == categoryID }) else { return [] }
        let summaries = Dictionary(
            (dependencies?.rules.all ?? []).map { ($0.id, $0.summary) }, uniquingKeysWith: { first, _ in first }
        )
        let rows = junkItems
            .filter { $0.ruleID.map(category.ruleIDs.contains) ?? false }
            // The path is asked for only between files of one size: it is slow to read.
            .sorted { $0.sizeOnDisk != $1.sizeOnDisk ? $0.sizeOnDisk > $1.sizeOnDisk : $0.path.path() < $1.path.path() }
            .map { item in
                JunkReviewItem(
                    id: item.id,
                    displayPath: displayPath(of: item.path),
                    size: item.sizeOnDisk,
                    freeable: item.size,
                    ruleID: item.ruleID,
                    ruleSummary: item.ruleID.flatMap { summaries[$0] }.map(SystemTexts.ruleSummary),
                    isIncluded: true,
                    skipReason: item.skipReason
                )
            }
        reviewRows[categoryID] = rows
        return rows
    }

    public func isJunkItemIncluded(_ id: ScanItem.ID) -> Bool {
        !excludedJunkItems.contains(id)
    }

    /// Checking or unchecking an item changes what Clean moves and the sizes shown.
    /// A skipped item (SPEC-021: in use or recently modified) can never be checked again.
    public func setJunkItem(_ id: ScanItem.ID, included: Bool) {
        guard !session.isCleaning else { return }
        if included {
            guard junkItems.first(where: { $0.id == id })?.skipReason == nil else { return }
            excludedJunkItems.remove(id)
        } else {
            excludedJunkItems.insert(id)
        }
        recomputeJunkSizes()
    }

    public func requestCleanJunk() {
        guard selectedJunkSize > 0, !session.isCleaning else { return }
        session.ask({
            PendingConfirmation(
                kind: .cleanJunk,
                title: loc("Clean \(selectedJunkSize.byteString)?"),
                message: loc("Selected items will be moved to the Trash. You can restore them from History."),
                confirmTitle: loc("Move to Trash"),
                isDestructive: false
            )
        }, unlessDryRun: startCleaningSelectedJunk)
    }

    public func startCleaningSelectedJunk() {
        guard session.canStart else { return }
        Task { await cleanSelectedJunk() }
    }

    /// Moves the items of the selected categories to the Trash. The user has already
    /// confirmed, so the Cleaner gets `confirmed: true`.
    public func cleanSelectedJunk() async {
        guard session.canStart else { return }
        let ruleIDs = junk.filter { junkSelection.contains($0.id) }.reduce(into: Set<String>()) { $0.formUnion($1.ruleIDs) }
        let items = junkItems.filter { item in
            !excludedJunkItems.contains(item.id) && (item.ruleID.map(ruleIDs.contains) ?? false)
        }
        await session.move(items)
    }

    /// Takes over a finished scan. SPEC-021: items marked in use or recently modified are never cleanable.
    func load(_ report: ScanReport) {
        junkItems = report.items.filter { $0.category == .systemJunk }
        excludedJunkItems = Set(report.items.filter { $0.skipReason != nil }.map(\.id))
        recomputeJunkSizes()
    }

    /// The items a clean moved are not unchecked any more.
    func forget(_ ids: [ScanItem.ID]) {
        excludedJunkItems.subtract(ids)
    }

    func hide(_ ignored: IgnoreList) {
        junkItems.removeAll(where: ignored.isIgnored)
        recomputeJunkSizes()
    }

    func itemsRemoved(_ paths: [URL]) {
        let gone = Set(paths.map { PathMath.path(of: $0) })
        junkItems.removeAll { gone.contains(PathMath.path(of: $0.path)) }
        recomputeJunkSizes()
    }

    /// The scan after an undo lists what came back.
    func itemsRestored() async {}

    /// A category's size counts only the items that will be cleaned (checked in the review).
    private func recomputeJunkSizes() {
        var sizes: [String: Int64] = [:]
        for item in junkItems where !excludedJunkItems.contains(item.id) {
            if let ruleID = item.ruleID { sizes[ruleID, default: 0] += item.size }
        }
        junk = junk.map { category in
            category.withSize(category.ruleIDs.reduce(0) { $0 + (sizes[$1] ?? 0) })
        }
    }

    private func displayPath(of url: URL) -> String {
        guard let home = dependencies?.homeDirectory else { return PathMath.path(of: url) }
        return PathMath.abbreviatingHome(url, homeDirectory: home)
    }
}
