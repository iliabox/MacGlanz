// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// System Junk (SPEC-004): categories with checkboxes and a floating Clean bar.
struct CleanupView: View {
    @Environment(CleanSession.self) private var session
    @Environment(ScanModel.self) private var smartScan
    @Environment(CleanupModel.self) private var cleanup
    /// Categories whose review table is open.
    @State private var expanded: Set<JunkCategory.ID> = []

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    PageHeader(
                        title: loc("System Junk"),
                        subtitle: loc("Safe to remove: apps recreate these files when needed. Everything goes to the Trash first.")
                    ) {
                        if session.isScanning {
                            Button(loc("Stop Scan"), systemImage: "stop.fill") {
                                smartScan.stopScan()
                            }
                            .buttonStyle(.glass)
                        } else {
                            Button(loc("Scan"), systemImage: "magnifyingglass") {
                                smartScan.startScan()
                            }
                            .buttonStyle(.glass)
                            .disabled(session.isCleaning)
                        }
                        Button(cleanup.allJunkSelected ? loc("Deselect All") : loc("Select All")) {
                            cleanup.toggleAllJunk()
                        }
                        .buttonStyle(.glass)
                    }
                    CleanResultBanner()
                    VStack(spacing: 0) {
                        ForEach(cleanup.junk) { item in
                            JunkRow(item: item, isExpanded: isExpanded(item.id))
                            if expanded.contains(item.id) {
                                JunkReviewList(categoryID: item.id)
                            }
                            if item.id != cleanup.junk.last?.id {
                                Divider().padding(.leading, 66)
                            }
                        }
                    }
                    .card(padding: 0)
                    TrashCard()
                }
                .padding(24)
                .padding(.bottom, 80)
            }
            ActionBar(
                summary: actionSummary,
                buttonTitle: session.cleanActionTitle,
                isEnabled: cleanup.selectedJunkSize > 0 && !session.isCleaning && !session.isScanning
            ) {
                cleanup.requestCleanJunk()
            }
        }
    }

    private func isExpanded(_ id: JunkCategory.ID) -> Binding<Bool> {
        Binding(
            get: { expanded.contains(id) },
            set: { open in
                if open {
                    expanded.insert(id)
                } else {
                    expanded.remove(id)
                }
            }
        )
    }

    private var actionSummary: String {
        if session.isCleaning {
            return session.isDryRun ? loc("Checking…") : loc("Moving to the Trash…")
        }
        return loc("Selected \(cleanup.selectedJunkSize.byteString) of \(cleanup.totalJunkSize.byteString)")
    }
}

/// The final report of a clean (REQ-JNK-04): what went to the Trash, with Undo.
struct CleanResultBanner: View {
    @Environment(CleanSession.self) private var session
    @Environment(HistoryModel.self) private var pastCleans

    var body: some View {
        switch session.phase {
        case .idle, .cleaning:
            EmptyView()
        case .finished(let operation) where operation.isBlockedByIgnoreList:
            banner(symbol: "exclamationmark.triangle.fill", tint: .orange, text: blockedText) {
                EmptyView()
            }
        case .finished(let operation) where operation.dryRun:
            // A check: nothing moved, nothing recorded, nothing to undo (REQ-SAF-04).
            banner(symbol: "checklist", tint: .blue, text: checkText(operation)) {
                EmptyView()
            }
        case .finished(let operation):
            banner(symbol: "checkmark.circle.fill", tint: .green, text: finishedText(operation)) {
                if pastCleans.canUndo(operation) {
                    Button(loc("Undo")) { session.startUndoingLastClean() }
                        .buttonStyle(.glass)
                }
            }
        case .undone(let failures):
            banner(
                symbol: failures == 0 ? "arrow.uturn.backward.circle.fill" : "exclamationmark.triangle.fill",
                tint: failures == 0 ? .blue : .orange,
                text: failures == 0 ? loc("Restored from the Trash") : loc("Some items could not be restored.")
            ) {
                EmptyView()
            }
        }
    }

    private var blockedText: String {
        loc("Nothing was moved: your list of ignored items is damaged, and it may name something you want to keep.") + "\n"
            + loc("Restore or delete the file ignore.json in ~/Library/Application Support/dev.aistra.macglanz, then try again.")
    }

    private func finishedText(_ operation: CleanOperation) -> String {
        let moved = loc("Moved to the Trash: \(operation.freedBytes.byteString)")
        return operation.hasProblems ? moved + "\n" + loc("Some items were skipped or could not be moved.") : moved
    }

    private func checkText(_ operation: CleanOperation) -> String {
        let bytes = operation.results.filter { $0.skipReason == .dryRun }.reduce(Int64(0)) { $0 + $1.size }
        let text = loc("Check: \(bytes.byteString) would go to the Trash. Nothing was moved.")
        let skipped = operation.results.contains { $0.skipReason != .dryRun }
        return skipped ? text + "\n" + loc("Some items would be skipped.") : text
    }

    private func banner<Action: View>(
        symbol: String, tint: Color, text: String, @ViewBuilder action: () -> Action
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(tint)
            Text(text)
                .font(.callout)
            Spacer(minLength: 12)
            action()
            Button(loc("Close"), systemImage: "xmark") { session.dismissCleanResult() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
        }
        .card(padding: 14)
    }
}

struct JunkRow: View {
    @Environment(CleanupModel.self) private var cleanup
    let item: JunkCategory
    @Binding var isExpanded: Bool

    var body: some View {
        HStack(spacing: 8) {
            toggle
            Button(isExpanded ? loc("Hide Items") : loc("Review Items"),
                   systemImage: isExpanded ? "chevron.up" : "chevron.down") {
                isExpanded.toggle()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help(isExpanded ? loc("Hide Items") : loc("Review Items"))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var toggle: some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 14) {
                SymbolTile(symbol: "folder", tint: item.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.body.weight(.semibold))
                    Text(item.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                Text(item.size.byteString)
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
            }
            .padding(.leading, 6)
        }
        .toggleStyle(.checkbox)
    }

    private var isOn: Binding<Bool> {
        Binding(
            get: { cleanup.isJunkSelected(item.id) },
            set: { cleanup.setJunk(item.id, selected: $0) }
        )
    }
}
