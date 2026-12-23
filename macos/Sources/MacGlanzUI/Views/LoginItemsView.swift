// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// Login items (SPEC-007 REQ-APP-05), read only: what starts at login, and a way to System
/// Settings to change it. MacGlanz enables, disables and removes nothing here.
struct LoginItemsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(loc("Background agents on this Mac. MacGlanz only lists them: change them in System Settings."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 12)
                Button(loc("Open Login Items Settings"), systemImage: "gear") { model.applications.openLoginItemSettings() }
                    .buttonStyle(.glass)
            }
            if model.applications.loginItems.isEmpty {
                ContentUnavailableView(loc("No launch agents found."), systemImage: "power")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.applications.loginItems) { item in
                    LoginItemRow(item: item)
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .card(padding: 6)
                Text(loc("\(model.applications.loginItemsStartingCount) of \(model.applications.loginItems.count) start at login"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .task { await model.applications.loadLoginItems() }
    }
}

private struct LoginItemRow: View {
    @Environment(AppModel.self) private var model
    let item: LoginItem

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: item.startsAtLogin ? "power.circle.fill" : "power.circle")
                .foregroundStyle(item.startsAtLogin ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                .accessibilityLabel(item.startsAtLogin ? loc("Starts at login") : loc("Does not start at login"))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.label)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(item.program.isEmpty ? loc("No program named") : item.program)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Text(item.scope == .currentUser ? loc("This user") : loc("All users"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Button(loc("Reveal in Finder"), systemImage: "folder") { model.applications.revealLoginItem(item) }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help(loc("Reveal in Finder"))
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button(loc("Reveal in Finder")) { model.applications.revealLoginItem(item) }
        }
    }
}
