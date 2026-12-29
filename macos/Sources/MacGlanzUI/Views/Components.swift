// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// Content-layer card. Liquid Glass is reserved for the navigation/control layer (see docs/07 §3),
/// so cards use a solid adaptive background.
struct CardModifier: ViewModifier {
    var padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: .rect(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(.separator.opacity(0.6), lineWidth: 0.5)
            }
    }
}

extension View {
    func card(padding: CGFloat = 20) -> some View {
        modifier(CardModifier(padding: padding))
    }
}

/// Large page title with a one-line explanation and optional trailing controls.
struct PageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        // Long translations make the controls wider: move them under the text instead of
        // squeezing the title until it breaks in the middle of a word.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom, spacing: 16) {
                heading.frame(minWidth: 260, idealWidth: 260, maxWidth: .infinity, alignment: .leading)
                trailing
            }
            VStack(alignment: .leading, spacing: 12) {
                heading.frame(maxWidth: .infinity, alignment: .leading)
                trailing
            }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.title.bold())
            Text(subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// Floating Liquid Glass bar with a running total and the primary action.
struct ActionBar: View {
    @Environment(CleanSession.self) private var session
    let summary: String
    let buttonTitle: String
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            Text(summary)
                .font(.callout)
                .monospacedDigit()
            if case let .cleaning(progress) = session.phase {
                ProgressView(value: progress)
                    .frame(width: 140)
            }
            Button(buttonTitle, action: action)
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(!isEnabled)
        }
        .padding(.leading, 20)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .capsule)
        .padding(.bottom, 16)
    }
}

/// Segmented storage bar: one fill per category, 2 pt gaps, free space as the track.
struct StorageBar: View {
    let segments: [StorageSegment]
    let capacity: Int64

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: StorageBarLayout.gap) {
                ForEach(StorageBarLayout.pieces(segments, capacity: capacity, width: proxy.size.width), id: \.segment.id) { piece in
                    Rectangle()
                        .fill(piece.segment.color)
                        .frame(width: piece.width)
                        .help("\(piece.segment.title): \(piece.segment.sizeText)")
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 22)
        .background(.fill.tertiary)
        .clipShape(.rect(cornerRadius: 6, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(loc("Storage by category"))
        .accessibilityValue(segments.map { "\($0.title) \($0.sizeText)" }.joined(separator: ", "))
    }
}

/// Legend under the storage bar: swatch + name + size (identity never by color alone).
struct StorageLegend: View {
    let segments: [StorageSegment]
    let free: Int64

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading, spacing: 8) {
            ForEach(segments) { segment in
                item(color: segment.color, title: segment.title, value: segment.sizeText)
            }
            item(color: Color.secondary.opacity(0.2), title: loc("Available"), value: free.byteString)
        }
    }

    private func item(color: Color, title: String, value: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10)
            Text(title)
            Text(value).foregroundStyle(.secondary)
        }
        .font(.caption)
        .accessibilityElement(children: .combine)
    }
}

/// Rounded tile standing in for an app icon until real icons are loaded (SPEC-007).
struct AppIconTile: View {
    let app: InstalledApp
    var side: CGFloat = 38

    var body: some View {
        RoundedRectangle(cornerRadius: side * 0.26, style: .continuous)
            .fill(app.tint.gradient)
            .frame(width: side, height: side)
            .overlay {
                Text(app.initial)
                    .font(.system(size: side * 0.45, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)
    }
}

/// Small rounded square holding an SF Symbol, tinted.
struct SymbolTile: View {
    let symbol: String
    let tint: Color
    var side: CGFloat = 34

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: side * 0.48, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: side, height: side)
            .background(tint.opacity(0.15), in: .rect(cornerRadius: side * 0.28, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Under a row whose removal frees less than the row's size: clones and hard links keep the rest.
struct SharedSpaceNote: View {
    let size: Int64
    let freeable: Int64

    var body: some View {
        if freeable < size {
            Text(loc("Shares disk space: removing it is sure to free only \(freeable.byteString)."))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}
