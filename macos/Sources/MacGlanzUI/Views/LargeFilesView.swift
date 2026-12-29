// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// Large & old files (SPEC-005): sortable table, filter, context menu, Move to Trash bar,
/// and the result of the last move with Undo.
struct LargeFilesView: View {
    @Environment(CleanSession.self) private var session
    @Environment(ScanModel.self) private var smartScan
    @Environment(Navigation.self) private var navigation
    @Environment(LargeFilesModel.self) private var largeFiles
    @Environment(ShredderModel.self) private var shredder
    @State private var sortOrder = [KeyPathComparator(\LargeFile.size, order: .reverse)]

    var body: some View {
        @Bindable var largeFiles = self.largeFiles
        ZStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(
                    title: loc("Large and Old Files"),
                    subtitle: loc("Files of 100 MB or more, or unchanged for a year and 10 MB or more.")
                ) {
                    Picker(loc("Filter"), selection: $largeFiles.fileFilter) {
                        ForEach(FileFilter.allCases) { filter in
                            Text(filter.title).tag(filter)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                if session.isScanning { WorkingPathLine() }
                CleanResultBanner()
                if let shredError = shredder.shredError {
                    Label(shredError, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.callout)
                }
                if largeFiles.files.isEmpty {
                    ContentUnavailableView {
                        Label(loc("No large or old files yet"), systemImage: AppSection.storage.symbol)
                    } description: {
                        Text(loc("Run a scan to find big files and old files you may no longer need."))
                    } actions: {
                        Button(loc("Run Smart Scan"), systemImage: "magnifyingglass") {
                            navigation.selection = .smartScan
                            smartScan.startScan()
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(session.isScanning || session.isCleaning)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    filesTable
                }
            }
            .padding(24)
            .padding(.bottom, 72)
            ActionBar(
                summary: summary,
                buttonTitle: session.moveFilesActionTitle,
                isEnabled: !largeFiles.fileSelection.isEmpty && !session.isCleaning && !session.isScanning
            ) {
                largeFiles.requestMoveFilesToTrash()
            }
        }
    }

    private var filesTable: some View {
        @Bindable var largeFiles = self.largeFiles
        let rows = largeFiles.visibleFiles.sorted(using: sortOrder)
        return Table(rows, selection: fileSelectionBinding, sortOrder: sortOrderBinding) {
            TableColumn(loc("Name"), value: \.name) { file in
                HStack(spacing: 10) {
                    Image(systemName: file.symbol)
                        .foregroundStyle(.secondary)
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(file.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(file.location)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        SharedSpaceNote(size: file.size, freeable: file.freeable)
                    }
                }
                .help("\(file.location)/\(file.name)")
            }
            TableColumn(loc("Kind"), value: \.kind)
                .width(min: 80, ideal: 110)
            TableColumn(loc("Modified"), value: \.modifiedAt) { file in
                Text(file.modifiedAt, format: .relative(presentation: .named))
            }
            .width(min: 100, ideal: 130)
            TableColumn(loc("Size"), value: \.size) { file in
                Text(file.size.byteString)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 70, ideal: 90)
        }
        .contextMenu(forSelectionType: LargeFile.ID.self) { ids in
            Button(loc("Reveal in Finder")) { largeFiles.revealFiles(ids) }
            Button(loc("Quick Look")) { largeFiles.quickLookFiles(ids) }
            Divider()
            Button(loc("Move to Trash")) {
                largeFiles.fileSelection = ids
                largeFiles.requestMoveFilesToTrash()
            }
            Button(loc("Add to Ignore List")) { largeFiles.ignoreFiles(ids) }
            if ids.count == 1, let id = ids.first, shredder.canShred(fileID: id) {
                Divider()
                Button(loc("Shred…")) { shredder.requestShred(fileID: id) }
            }
        }
        .clipShape(.rect(cornerRadius: 16, style: .continuous))
    }

    /// Writing `fileSelection` straight from the table's selection delegate reloads the table
    /// reentrantly (AppKit: "reentrant operation in its NSTableView delegate"), so the model
    /// write is deferred to the next runloop turn.
    private var fileSelectionBinding: Binding<Set<LargeFile.ID>> {
        Binding(
            get: { largeFiles.fileSelection },
            set: { newSelection in DispatchQueue.main.async { largeFiles.fileSelection = newSelection } }
        )
    }

    /// Same for `sortOrder`: a header click reports the new sort descriptors through the table
    /// delegate, and writing `@State` synchronously there reloads the table reentrantly.
    private var sortOrderBinding: Binding<[KeyPathComparator<LargeFile>]> {
        Binding(
            get: { sortOrder },
            set: { newOrder in DispatchQueue.main.async { sortOrder = newOrder } }
        )
    }

    private var summary: String {
        if largeFiles.fileSelection.isEmpty {
            return loc("Select files you no longer need")
        }
        return loc("Selected \(largeFiles.fileSelection.count) · \(largeFiles.selectedFilesSize.byteString)")
    }
}
