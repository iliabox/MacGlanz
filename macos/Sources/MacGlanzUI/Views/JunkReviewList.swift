// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// The review table of one junk category (SPEC-004 REQ-JNK-04, REQ-RUL-07): every item with
/// its path, size and the rule that found it. Unchecked items stay where they are.
struct JunkReviewList: View {
    @Environment(CleanupModel.self) private var cleanup
    let categoryID: JunkCategory.ID

    var body: some View {
        let items = cleanup.reviewItems(in: categoryID)
        // Lazy: a category can hold thousands of files, and building every row froze the window.
        LazyVStack(alignment: .leading, spacing: 0) {
            if items.isEmpty {
                Text(loc("Nothing found here. Run a scan to see the items."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 10)
            } else {
                let skipped = items.filter { $0.skipReason != nil }.count
                if skipped > 0 {
                    // SPEC-021 REQ-TMP-05: the skipped count is distinct, and Clean never
                    // touches these files.
                    Text(loc("\(skipped) files skipped (in use or recently modified)"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                }
                ForEach(items) { item in
                    JunkReviewRow(item: item)
                }
            }
        }
        .padding(.leading, 66)
        .padding(.trailing, 18)
        .padding(.bottom, 8)
    }
}

struct JunkReviewRow: View {
    @Environment(CleanSession.self) private var session
    @Environment(CleanupModel.self) private var cleanup
    let item: JunkReviewItem

    var body: some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.displayPath)
                        .font(.callout.monospaced())
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(item.displayPath)
                    Text(rowText)
                        .font(.caption)
                        .foregroundStyle(item.skipReason == nil ? .secondary : Color.orange)
                        .lineLimit(1)
                    SharedSpaceNote(size: item.size, freeable: item.freeable)
                }
                Spacer(minLength: 12)
                Text(item.size.byteString)
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(item.isIncluded ? .primary : .secondary)
            }
        }
        .toggleStyle(.checkbox)
        .disabled(session.isCleaning || item.skipReason != nil)
        .padding(.vertical, 6)
    }

    /// "Summary · rule.id" (CON-01: every item names the rule that found it); a skipped item
    /// (SPEC-021) shows the skip reason instead and stays unchecked.
    private var rowText: String {
        if let skipReason = item.skipReason {
            switch skipReason {
            case .inUse: return loc("Skipped — in use")
            case .changedSinceScan: return loc("Skipped — changed since the scan")
            default: return loc("Skipped — recently modified")
            }
        }
        return [item.ruleSummary, item.ruleID].compactMap(\.self).joined(separator: " · ")
    }

    private var isOn: Binding<Bool> {
        Binding(
            get: { item.isIncluded },
            set: { cleanup.setJunkItem(item.id, included: $0) }
        )
    }
}
