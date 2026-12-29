// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// What an automatic clean may take, and what it only reports.
public struct AutoCleanSelection: Sendable, Equatable {
    public let toClean: [ScanItem]
    public let reportedOnly: [ScanItem]
    /// The items the cap alone kept, also listed in `reportedOnly`.
    public let overCap: [ScanItem]
    /// The items dropped because their program started, or could no longer be told, while sizes were
    /// measured. Also listed in `reportedOnly`.
    public let startedInUse: [ScanItem]
    public var reachedCap: Bool { !overCap.isEmpty }
}

/// Auto-clean limits (SPEC-013 REQ-AUT-04 and §7): only items found by a `safe` rule, in order,
/// as long as the total stays within the cap; an item that does not fit is skipped. `caution` and `neverAuto` items and
/// items without a rule are only reported. This is not configurable. Protected paths and the
/// ignore list are still checked by the Cleaner (SPEC-001).
public struct AutoCleanPolicy: Sendable, Equatable {
    public static let defaultCapBytes: Int64 = 10 * 1_073_741_824

    public let capBytes: Int64

    public init(capBytes: Int64 = defaultCapBytes) {
        self.capBytes = capBytes
    }

    /// `measure` gives the size an item has right now (SPEC-022 REQ-SEC-06): the cap counts those bytes,
    /// not the ones stored when the item was scanned, and an item whose size is not complete, or
    /// cannot be measured, is only reported. Without it the stored sizes are used.
    public func select(
        _ items: [ScanItem], rules: RuleSet, conditions: AutoCleanConditions = AutoCleanConditions(),
        measure: ((ScanItem) -> (bytes: Int64, complete: Bool))? = nil
    ) -> AutoCleanSelection {
        var toClean: [ScanItem] = []
        var reported: [ScanItem] = []
        var total: Int64 = 0
        var overCap: [ScanItem] = []
        // Asked once per rule: a scan can hold thousands of items of the same one.
        var asked: [String: (rule: PathRule, inUse: Bool)] = [:]
        for item in items {
            guard let rule = Self.eligibleRule(for: item, rules: rules) else {
                reported.append(item)
                continue
            }
            let isInUse = asked[rule.id]?.inUse ?? conditions.isInUse(rule)
            asked[rule.id] = (rule, isInUse)
            guard !isInUse, !conditions.isTooNew(item.path, for: rule) else {
                reported.append(item)
                continue
            }
            let size: Int64
            if let measure {
                let measured = measure(item)
                guard measured.complete else {
                    reported.append(item)
                    continue
                }
                size = measured.bytes
            } else {
                // The cap stays on what the item takes, not only on what is sure to be freed.
                size = item.sizeOnDisk
            }
            if total + size > capBytes {
                overCap.append(item)
                reported.append(item)
                continue
            }
            total += size
            toClean.append(item)
        }
        // Measuring can take long: ask again, with nothing remembered, just before the items are handed over.
        let started = Set(asked.values.filter { !$0.inUse && conditions.isInUse($0.rule) }.map(\.rule.id))
        let isStarted = { (item: ScanItem) in item.ruleID.map(started.contains) ?? false }
        let startedInUse = toClean.filter(isStarted)
        return AutoCleanSelection(
            toClean: toClean.filter { !isStarted($0) }, reportedOnly: reported + startedInUse,
            overCap: overCap.filter { !isStarted($0) }, startedInUse: startedInUse
        )
    }

    /// A `safe` rule reports the item's path under the same id (SPEC-022 REQ-SEC-01: the id written in a
    /// report authorizes nothing the rules do not say about that path), the item can be proven
    /// unchanged since its scan (REQ-SEC-03), and it is not a temporary file (SPEC-021 REQ-TMP-06/§7:
    /// never auto-cleaned, even if a rule file marks them safe).
    private static func eligibleRule(for item: ScanItem, rules: RuleSet) -> PathRule? {
        guard item.fileID != nil, let id = item.ruleID, !id.hasPrefix(RuleSet.tmpRuleIDPrefix),
              let owner = owner(of: item.path, in: rules), owner.id == id, owner.safety == .safe,
              !owner.isPlugin else { return nil }
        return owner
    }

    /// The rule that reports this path: the one matching it, or the one owning the whole folder.
    private static func owner(of path: URL, in rules: RuleSet) -> PathRule? {
        rules.rule(for: path) ?? rules.subtreeOwner(of: path)
    }
}
