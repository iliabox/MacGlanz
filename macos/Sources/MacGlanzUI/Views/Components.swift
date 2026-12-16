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
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.title.bold())
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            trailing
        }
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// Floating Liquid Glass bar with a running total and the primary action.
struct ActionBar: View {
    let summary: String
    let buttonTitle: String
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            Text(summary)
                .font(.callout)
                .monospacedDigit()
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
            HStack(spacing: 2) {
                ForEach(segments) { segment in
                    Rectangle()
                        .fill(segment.color)
                        .frame(width: width(of: segment, in: proxy.size.width))
                        .help("\(segment.title): \(segment.size.byteString)")
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 22)
        .background(.fill.tertiary)
        .clipShape(.rect(cornerRadius: 6, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(loc("Storage by category"))
        .accessibilityValue(segments.map { "\($0.title) \($0.size.byteString)" }.joined(separator: ", "))
    }

    private func width(of segment: StorageSegment, in total: CGFloat) -> CGFloat {
        guard capacity > 0 else { return 0 }
        return max(0, total * CGFloat(segment.size) / CGFloat(capacity) - 2)
    }
}

/// Legend under the storage bar: swatch + name + size (identity never by color alone).
struct StorageLegend: View {
    let segments: [StorageSegment]
    let free: Int64

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading, spacing: 8) {
            ForEach(segments) { segment in
                item(color: segment.color, title: segment.title, size: segment.size)
            }
            item(color: Color.secondary.opacity(0.2), title: loc("Available"), size: free)
        }
    }

    private func item(color: Color, title: String, size: Int64) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10)
            Text(title)
            Text(size.byteString).foregroundStyle(.secondary)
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
