// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// What an automatic clean may take, and what it only reports.
public struct AutoCleanSelection: Sendable, Equatable {
    public let toClean: [ScanItem]
    public let reportedOnly: [ScanItem]
    /// The next safe item would have passed the cap, so the run stopped there.
    public let reachedCap: Bool
}

/// Auto-clean limits (SPEC-013 REQ-AUT-04 and §7): only items found by a `safe` rule, in order,
/// until the next one would pass the cap; then the run stops. `caution` and `neverAuto` items and
/// items without a rule are only reported. This is not configurable. Protected paths and the
/// ignore list are still checked by the Cleaner (SPEC-001).
public struct AutoCleanPolicy: Sendable, Equatable {
    public static let defaultCapBytes: Int64 = 10 * 1_073_741_824

    public let capBytes: Int64

    public init(capBytes: Int64 = defaultCapBytes) {
        self.capBytes = capBytes
    }

    public func select(_ items: [ScanItem], rules: RuleSet) -> AutoCleanSelection {
        let safety = Dictionary(rules.all.map { ($0.id, $0.safety) }) { first, _ in first }
        var toClean: [ScanItem] = []
        var reported: [ScanItem] = []
        var total: Int64 = 0
        var reachedCap = false
        for item in items {
            // SPEC-021 REQ-TMP-06/§7: temporary files are never auto-cleaned, even if a rule
            // file would mark them safe.
            guard !reachedCap, let rule = item.ruleID, safety[rule] == .safe,
                  !rule.hasPrefix(RuleSet.tmpRuleIDPrefix)
            else {
                reported.append(item)
                continue
            }
            if total + item.size > capBytes {
                reachedCap = true
                reported.append(item)
                continue
            }
            total += item.size
            toClean.append(item)
        }
        return AutoCleanSelection(toClean: toClean, reportedOnly: reported, reachedCap: reachedCap)
    }
}
