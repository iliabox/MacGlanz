// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

extension EnvironmentValues {
    @Entry var workFeed: WorkFeed?
}

/// The folder being read right now, so a long scan is seen to move. It looks at the feed five times
/// a second, however fast the scan goes, and keeps its height so nothing jumps.
struct WorkingPathLine: View {
    @Environment(\.workFeed) private var feed

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { _ in
            Text((feed?.current.map { ($0 as NSString).abbreviatingWithTildeInPath }) ?? " ")
                .font(.caption.monospaced())
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity)
        }
        // Changing many times a second, it would only be noise when read aloud.
        .accessibilityHidden(true)
    }
}

/// A whole screen that waits: what is being done and what is being read.
struct LoadingView: View {
    let title: String

    var body: some View {
        VStack(spacing: 10) {
            ProgressView(title)
            WorkingPathLine()
                .frame(maxWidth: 520)
        }
        .padding()
    }
}

/// A small spinner with what is being done, next to the button that started it.
struct BusyLine: View {
    let title: String

    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(title)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }
}
