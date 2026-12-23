// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// Leftovers of removed apps (SPEC-007 REQ-APP-04): found on request by exact bundle id, nothing
/// checked; the person checks what to move to the Trash.
struct OrphansView: View {
    @Environment(AppModel.self) private var model

    private var explanation: String {
        loc("Files left by apps that are no longer installed, found by their exact bundle ID. Nothing is checked: look before you move.")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(explanation)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 12)
                Button(loc("Find Leftovers"), systemImage: "magnifyingglass") { model.applications.startFindingOrphans() }
                    .buttonStyle(.glass)
                    .disabled(model.applications.orphanPhase == .searching || model.isCleaning)
            }
            content
            if model.applications.orphanPhase == .ready, !model.applications.orphans.isEmpty {
                HStack {
                    Text(loc("\(model.applications.orphansToMoveCount) marked · \(model.applications.orphansToMoveSize.byteString)"))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(model.moveFilesActionTitle) { model.applications.requestMoveOrphansToTrash() }
                        .buttonStyle(.glassProminent)
                        .disabled(model.applications.orphansToMoveCount == 0 || model.isCleaning || model.isScanning)
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.applications.orphanPhase {
        case .idle:
            ContentUnavailableView {
                Label(loc("Find leftovers of removed apps"), systemImage: "shippingbox")
            } description: {
                Text(loc("MacGlanz only reads your Library. Nothing is changed."))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .searching:
            ProgressView(loc("Looking for leftovers…"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready where model.applications.orphans.isEmpty:
            ContentUnavailableView(loc("No leftovers found."), systemImage: "checkmark.circle")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready:
            List {
                ForEach(model.applications.orphans) { orphan in
                    Section {
                        ForEach(orphan.leftovers) { leftover in
                            OrphanRow(leftover: leftover)
                        }
                    } header: {
                        Toggle(
                            isOn: Binding(
                                get: { model.applications.isOrphanChecked(orphan) },
                                set: { _ in model.applications.toggleOrphan(orphan) }
                            )
                        ) {
                            Text(verbatim: "\(orphan.bundleID) · \(orphan.size.byteString)")
                        }
                        .toggleStyle(.checkbox)
                    }
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .card(padding: 6)
        }
    }
}

private struct OrphanRow: View {
    @Environment(AppModel.self) private var model
    let leftover: Leftover

    var body: some View {
        HStack(spacing: 10) {
            Toggle(
                loc("Move to Trash"),
                isOn: Binding(
                    get: { model.applications.isOrphanLeftoverChecked(leftover) },
                    set: { _ in model.applications.toggleOrphanLeftover(leftover) }
                )
            )
            .toggleStyle(.checkbox)
            .labelsHidden()
            Text(model.displayPath(leftover.path))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            Text(leftover.size.byteString)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .contextMenu {
            Button(loc("Reveal in Finder")) { model.revealPath(leftover.path) }
        }
    }
}
