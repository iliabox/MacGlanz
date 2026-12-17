// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// Every place an agent's plan touches, in a short scrolling list (SPEC-016 §5).
struct AgentRequestLocations: View {
    let locations: [AgentRequestLocation]
    private static let rowHeight: CGFloat = 30
    private static let visibleRows = 5.5

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(locations.enumerated()), id: \.offset) { _, location in
                    row(location)
                }
            }
        }
        // A menu bar panel takes its height from the content, and a scroll view has none of its own.
        .frame(height: min(CGFloat(locations.count), Self.visibleRows) * Self.rowHeight)
    }

    private func row(_ location: AgentRequestLocation) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: location.path)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(verbatim: details(location))
                .foregroundStyle(.secondary)
        }
        .font(.caption)
        .frame(height: Self.rowHeight)
        .help(Text(verbatim: location.path))
        .accessibilityElement(children: .combine)
    }

    private func details(_ location: AgentRequestLocation) -> String {
        let size = location.totalBytes.byteString
        return location.itemCount == 1 ? size : "× \(location.itemCount.formatted()) · \(size)"
    }
}
