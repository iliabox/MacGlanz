// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// Changes (SPEC-015 REQ-HST-02): the diff of two stored snapshots — the last two by default,
/// any two when picked — grouped by top-level folder, largest change first.
struct ChangesView: View {
    @Environment(DiskHistoryModel.self) private var diskHistory

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(
                title: loc("Changes"),
                subtitle: loc("What grew, shrank, appeared or disappeared between two scans.")
            ) {
                if diskHistory.diskSnapshots.count >= 2 {
                    HStack(spacing: 12) {
                        Picker(loc("Older snapshot"), selection: indexBinding(older: true)) {
                            ForEach(Array(diskHistory.diskSnapshots.enumerated()), id: \.offset) { index, snapshot in
                                Text(snapshot.takenAt.formatted(date: .abbreviated, time: .shortened))
                                    .tag(index)
                            }
                        }
                        Picker(loc("Newer snapshot"), selection: indexBinding(older: false)) {
                            ForEach(Array(diskHistory.diskSnapshots.enumerated()), id: \.offset) { index, snapshot in
                                Text(snapshot.takenAt.formatted(date: .abbreviated, time: .shortened))
                                    .tag(index)
                            }
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            if diskHistory.isLoading {
                BusyLine(title: loc("Comparing scans…"))
            }
            if let summary = diskHistory.changesSummary {
                ScrollView {
                    // Lazy, here and in the cards: two snapshots can differ by tens of thousands of
                    // files, and building every row froze the window.
                    LazyVStack(alignment: .leading, spacing: 16) {
                        Text(loc("Total: \(Self.signed(summary.totalDelta))"))
                            .font(.title3.bold())
                            .card(padding: 16)
                        ForEach(summary.folders) { folder in
                            FolderChangesCard(folder: folder)
                        }
                    }
                    .padding(.bottom, 24)
                }
            } else if !diskHistory.isLoading {
                ContentUnavailableView {
                    Label(loc("No previous snapshot"), systemImage: AppSection.changes.symbol)
                } description: {
                    Text(loc("Run a scan, then scan again: the changes between the two appear here."))
                }
                .frame(maxWidth: .infinity)
                .card()
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(24)
        .task { await diskHistory.loadDiskHistory() }
    }

    /// "+2.0 GB" / "-1.5 GB".
    static func signed(_ value: Int64) -> String {
        (value < 0 ? "-" : "+") + abs(value).byteString
    }

    /// @Environment gives no projected value, so the pickers bind explicitly.
    private func indexBinding(older: Bool) -> Binding<Int> {
        Binding(
            get: { older ? diskHistory.changesOlderIndex : diskHistory.changesNewerIndex },
            set: { if older { diskHistory.changesOlderIndex = $0 } else { diskHistory.changesNewerIndex = $0 } }
        )
    }
}

/// One top-level folder's changes (REQ-HST-02), its own entries sorted by |delta|.
private struct FolderChangesCard: View {
    let folder: FolderChanges

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(folder.folder, systemImage: "folder")
                    .font(.headline)
                Spacer()
                Text(ChangesView.signed(folder.delta))
                    .font(.headline)
                    .foregroundStyle(folder.delta < 0 ? .green : .primary)
            }
            ForEach(folder.changes, id: \.path) { change in
                HStack {
                    Text(change.path)
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Text(ChangesView.signed(change.delta))
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .card(padding: 18)
    }
}

/// The one-line home summary (SPEC-015 REQ-HST-03): "Since last scan: +12.4 GB (Downloads +8.1 GB)".
struct ChangesSummaryLine: View {
    @Environment(DiskHistoryModel.self) private var diskHistory

    var body: some View {
        if let summary = diskHistory.changesSummary {
            let top = summary.folders.prefix(2)
                .map { "\($0.folder) \(ChangesView.signed($0.delta))" }
                .joined(separator: ", ")
            if summary.totalDelta != 0 {
                Text(loc("Since last scan: \(ChangesView.signed(summary.totalDelta)) (\(top))"))
            } else {
                Text(loc("Since last scan: no change"))
            }
        }
    }
}
