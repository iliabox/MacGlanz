// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// Leftovers of removed apps (SPEC-007 REQ-APP-04): found on request by exact bundle id, nothing
/// checked; the person checks what to move to the Trash.
struct OrphansView: View {
    @Environment(CleanSession.self) private var session
    @Environment(OrphansModel.self) private var orphans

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
                Button(loc("Find Leftovers"), systemImage: "magnifyingglass") { orphans.startFindingOrphans() }
                    .buttonStyle(.glass)
                    .disabled(orphans.orphanPhase == .searching || session.isCleaning)
            }
            content
            if orphans.orphanPhase == .ready, !orphans.orphans.isEmpty {
                HStack {
                    Text(loc("\(orphans.orphansToMoveCount) marked · \(orphans.orphansToMoveSize.byteString)"))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(session.moveFilesActionTitle) { orphans.requestMoveOrphansToTrash() }
                        .buttonStyle(.glassProminent)
                        .disabled(orphans.orphansToMoveCount == 0 || session.isCleaning || session.isScanning)
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch orphans.orphanPhase {
        case .idle:
            ContentUnavailableView {
                Label(loc("Find leftovers of removed apps"), systemImage: "shippingbox")
            } description: {
                Text(loc("MacGlanz only reads your Library. Nothing is changed."))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .searching:
            LoadingView(title: loc("Looking for leftovers…"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready where orphans.orphans.isEmpty:
            ContentUnavailableView(loc("No leftovers found."), systemImage: "checkmark.circle")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready:
            List {
                ForEach(orphans.orphans) { orphan in
                    Section {
                        ForEach(orphan.leftovers) { leftover in
                            OrphanRow(leftover: leftover)
                        }
                    } header: {
                        Toggle(
                            isOn: Binding(
                                get: { orphans.isOrphanChecked(orphan) },
                                set: { _ in orphans.toggleOrphan(orphan) }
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
    @Environment(PathsModel.self) private var paths
    @Environment(OrphansModel.self) private var orphans
    let leftover: Leftover

    var body: some View {
        HStack(spacing: 10) {
            Toggle(
                loc("Move to Trash"),
                isOn: Binding(
                    get: { orphans.isOrphanLeftoverChecked(leftover) },
                    set: { _ in orphans.toggleOrphanLeftover(leftover) }
                )
            )
            .toggleStyle(.checkbox)
            .labelsHidden()
            VStack(alignment: .leading, spacing: 2) {
                Text(paths.displayPath(leftover.path))
                    .lineLimit(1)
                    .truncationMode(.middle)
                SharedSpaceNote(size: leftover.size, freeable: leftover.freeableSize)
            }
            Spacer(minLength: 8)
            Text(leftover.size.byteString)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .contextMenu {
            Button(loc("Reveal in Finder")) { paths.revealPath(leftover.path) }
        }
    }
}
