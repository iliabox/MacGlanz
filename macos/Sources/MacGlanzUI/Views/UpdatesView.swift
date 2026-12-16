// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// App updates (SPEC-007 REQ-APP-06, owner decision 5A): checked only when the person presses
/// Check for Updates. Newer versions are listed with Open App; the app updates itself.
struct UpdatesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(explanation)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 12)
                Button(loc("Check for Updates"), systemImage: "arrow.triangle.2.circlepath") {
                    Task { await model.checkForUpdates() }
                }
                .buttonStyle(.glass)
                .disabled(model.updateCheck == .checking)
            }
            content
        }
    }

    private var explanation: String {
        loc("MacGlanz reads the update feeds apps name themselves, only when you ask. It downloads and installs nothing.")
    }

    @ViewBuilder private var content: some View {
        switch model.updateCheck {
        case .idle:
            ContentUnavailableView(
                loc("Updates are not checked yet"), systemImage: "arrow.down.app",
                description: Text(loc("App Store apps are updated in the App Store."))
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .checking:
            ProgressView(loc("Checking for updates…"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .done(let result) where result.updates.isEmpty:
            ContentUnavailableView(loc("All checked apps are up to date"), systemImage: "checkmark.circle")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            summary(result)
        case .done(let result):
            List(result.updates) { update in
                UpdateRow(update: update)
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .card(padding: 6)
            summary(result)
        }
    }

    private func summary(_ result: UpdateCheckResult) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(loc("Apps with an update feed: \(result.checked)"))
            if result.failed > 0 {
                Text(loc("Feeds that could not be read: \(result.failed)"))
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

private struct UpdateRow: View {
    @Environment(AppModel.self) private var model
    let update: AppUpdate

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.app")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(update.name)
                Text(verbatim: "\(update.installedVersion) → \(update.newVersion)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button(loc("Open App")) { model.openApp(for: update) }
                .buttonStyle(.borderless)
        }
        .padding(.vertical, 2)
    }
}
