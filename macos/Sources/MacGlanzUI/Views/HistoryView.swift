// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// History: cleans with Undo, and every logged action (SPEC-014), one tab each.
struct HistoryScreen: View {
    private enum Tab: Hashable {
        case cleans
        case activity
    }

    @State private var tab = Tab.cleans

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(
                title: loc("History"),
                subtitle: tab == .cleans
                    ? loc("Every clean, newest first. Undo puts the items back from the Trash.")
                    : loc("Everything MacGlanz did, newest first. The log stays on this Mac.")
            ) {
                Picker(loc("View"), selection: $tab) {
                    Text(loc("Cleans")).tag(Tab.cleans)
                    Text(loc("Activity")).tag(Tab.activity)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            switch tab {
            case .cleans: HistoryView()
            case .activity: ActivityView()
            }
        }
        .padding(24)
    }
}

/// History (SPEC-001 REQ-SAF-05, SPEC-004 REQ-JNK-04): every clean, newest first, each undoable once.
struct HistoryView: View {
    @Environment(Navigation.self) private var navigation
    @Environment(HistoryModel.self) private var pastCleans

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if pastCleans.isLoading && pastCleans.history.isEmpty {
                    ProgressView(loc("Reading the history…"))
                        .frame(maxWidth: .infinity)
                        .card()
                } else if pastCleans.history.isEmpty {
                    ContentUnavailableView {
                        Label(loc("No cleans yet"), systemImage: AppSection.history.symbol)
                    } description: {
                        Text(loc("When you clean, the operation appears here and can be undone."))
                    } actions: {
                        Button(loc("Go to Smart Scan"), systemImage: "gauge.with.dots.needle.67percent") {
                            navigation.selection = .smartScan
                        }
                        .buttonStyle(.glassProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .card()
                } else {
                    VStack(spacing: 0) {
                        ForEach(pastCleans.history) { operation in
                            HistoryRow(operation: operation)
                            if operation.id != pastCleans.history.last?.id {
                                Divider().padding(.leading, 66)
                            }
                        }
                    }
                    .card(padding: 0)
                }
            }
        }
        .task { await pastCleans.loadHistory() }
    }
}

struct HistoryRow: View {
    @Environment(HistoryModel.self) private var pastCleans
    let operation: CleanOperation

    var body: some View {
        HStack(spacing: 14) {
            SymbolTile(
                symbol: operation.undoneAt == nil ? "trash" : "arrow.uturn.backward",
                tint: operation.undoneAt == nil ? .green : .blue
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(operation.startedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.body.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Text(operation.freedBytes.byteString)
                .font(.body.weight(.semibold))
                .monospacedDigit()
            if pastCleans.undoing == operation.id {
                BusyLine(title: loc("Putting back…"))
            } else if pastCleans.canUndo(operation) {
                Button(loc("Undo")) { pastCleans.startUndo(operation.id) }
                    .buttonStyle(.glass)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var detail: String {
        let items = loc("Items: \(operation.movedResults.count)")
        guard let undoneAt = operation.undoneAt else { return items }
        return items + " · " + loc("Undone \(undoneAt.formatted(date: .abbreviated, time: .shortened))")
    }
}
