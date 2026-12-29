// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MacGlanzCore
import SwiftUI

/// Duplicates (SPEC-006): groups of identical files. One copy of each always stays and can never
/// be marked; nothing is marked after a search until the person marks copies by hand or with
/// the bulk buttons. Marked copies go to the Trash together.
struct DuplicatesView: View {
    @Environment(CleanSession.self) private var session
    private let edition = EditionFeatures()
    @Environment(DuplicatesModel.self) private var duplicates
    @Environment(SimilarPhotosModel.self) private var similarPhotos

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(
                title: loc("Duplicates"),
                subtitle: loc("Files with exactly the same content. One copy of each always stays.")
            ) {
                Button(loc("Find Duplicates"), systemImage: "doc.on.doc") { duplicates.startFindingDuplicates() }
                    .buttonStyle(.glassProminent)
                    .disabled(duplicates.isFindingDuplicates || session.isCleaning)
            }
            CleanResultBanner()
            content
            if !duplicates.duplicateWarnings.isEmpty {
                Label(loc("Some files could not be read."), systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if duplicates.duplicatePhase == .ready, !duplicates.duplicateGroups.isEmpty {
                actionBar
            }
            Divider()
            similarPhotosSection
        }
        .padding(24)
    }

    /// SPEC-017: near-identical photos. Read-only find; the person marks copies, and only marked
    /// copies (with their Live Photo `.mov` companions) go to the Trash.
    private var similarPhotosSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            PageHeader(
                title: loc("Similar Photos"),
                subtitle: edition.similarPhotosSubtitle
            ) {
                if similarPhotos.isFindingSimilarPhotos {
                    ProgressView()
                        .controlSize(.small)
                    Button(loc("Stop"), systemImage: "stop.fill") { similarPhotos.stopFindingSimilarPhotos() }
                        .buttonStyle(.glass)
                } else {
                    Button(loc("Find Similar Photos"), systemImage: "photo.on.rectangle.angled") {
                        similarPhotos.startFindingSimilarPhotos()
                    }
                    .buttonStyle(.glass)
                    .disabled(session.isCleaning || !similarPhotos.hasFolderToSearch)
                }
            }
            if similarPhotos.choosesFolders { SimilarPhotoFolders() }
            if case .ready = similarPhotos.state.phase, !similarPhotos.similarPhotoGroups.isEmpty {
                List {
                    ForEach(similarPhotos.similarPhotoGroups) { group in
                        Section {
                            ForEach(group.photos, id: \.path) { photo in
                                SimilarPhotoRow(photo: photo)
                            }
                        } header: {
                            Text(loc("\(group.photos.count) similar photos"))
                        }
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .card(padding: 6)
                .frame(maxHeight: 320)
                HStack {
                    Text(loc("\(similarPhotos.similarPhotosToMoveCount) marked"))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(session.moveFilesActionTitle) { similarPhotos.requestMoveSimilarPhotosToTrash() }
                        .buttonStyle(.glassProminent)
                        .disabled(similarPhotos.similarPhotosToMoveCount == 0 || session.isCleaning || session.isScanning)
                }
            } else if case .ready = similarPhotos.state.phase {
                ContentUnavailableView(loc("No similar photos found."), systemImage: "checkmark.circle")
            }
            if similarPhotos.isFindingSimilarPhotos { WorkingPathLine() }
            if !similarPhotos.similarPhotoPlaceholders.isEmpty {
                let skipped = similarPhotos.similarPhotoPlaceholders.count
                Label(loc("\(skipped) iCloud-only photos were not downloaded and were not compared."),
                      systemImage: "icloud.and.arrow.down")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !similarPhotos.similarPhotoWarnings.isEmpty {
                Label(loc("Some photos could not be read."), systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch duplicates.duplicatePhase {
        case .idle:
            ContentUnavailableView {
                Label(loc("Find duplicate files"), systemImage: "doc.on.doc")
            } description: {
                Text(edition.duplicatesExplanation)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .searching(let progress):
            VStack(spacing: 8) {
                ProgressView(value: progress) { Text(loc("Comparing files…")) }
                WorkingPathLine()
            }
            .frame(maxWidth: 420)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready where duplicates.duplicateGroups.isEmpty:
            ContentUnavailableView(loc("No duplicates found."), systemImage: "checkmark.circle")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready:
            List {
                ForEach(duplicates.duplicateGroups) { group in
                    Section {
                        ForEach([group.original] + group.copies, id: \.self) { path in
                            DuplicateRow(group: group, path: path)
                        }
                    } header: {
                        Text(loc("\(group.original.lastPathComponent) · \(group.copies.count + 1) copies of \(group.size.byteString)"))
                    }
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .card(padding: 6)
        }
    }

    private var actionBar: some View {
        HStack {
            Button(loc("Select All Except One Copy")) { duplicates.selectAllDuplicatesExceptKeepers() }
                .disabled(
                    duplicates.duplicatesToMoveCount == duplicates.markableDuplicatesCount
                        || session.isCleaning || session.isScanning
                )
            Button(loc("Deselect All")) { duplicates.deselectAllDuplicates() }
                .disabled(duplicates.duplicatesToMoveCount == 0 || session.isCleaning || session.isScanning)
            Text(loc("\(duplicates.duplicatesToMoveCount) marked · \(duplicates.duplicatesToMoveSize.byteString)"))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Spacer()
            Button(session.moveFilesActionTitle) { duplicates.requestMoveDuplicatesToTrash() }
                .buttonStyle(.glassProminent)
                .disabled(duplicates.duplicatesToMoveCount == 0 || session.isCleaning || session.isScanning)
        }
    }
}

/// The folders Similar Photos searches, with the buttons that change them.
private struct SimilarPhotoFolders: View {
    @Environment(CleanSession.self) private var session
    @Environment(PathsModel.self) private var paths
    @Environment(SimilarPhotosModel.self) private var similarPhotos

    private let drives = NSWorkspace.shared.notificationCenter

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(similarPhotos.folderRows) { row in
                HStack(spacing: 8) {
                    Image(systemName: row.status == .searched ? "folder" : "exclamationmark.triangle")
                        .accessibilityHidden(true)
                    Text(paths.displayPath(row.folder))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let note = note(for: row.status) {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    Spacer()
                    if !row.isDefault {
                        Button(loc("Remove")) { similarPhotos.removeFolder(row) }
                            .buttonStyle(.borderless)
                            .disabled(isBusy)
                    }
                }
            }
            Button(loc("Add Folder…"), systemImage: "plus") {
                if let url = FolderPicker.pick(message: loc("Choose a folder with photos")) {
                    similarPhotos.addFolder(url)
                }
            }
            .buttonStyle(.borderless)
            .disabled(isBusy)
        }
        .card(padding: 10)
        .onAppear { similarPhotos.refreshFolders() }
        .onReceive(drives.publisher(for: NSWorkspace.didMountNotification)) { _ in similarPhotos.refreshFolders() }
        .onReceive(drives.publisher(for: NSWorkspace.didUnmountNotification)) { _ in similarPhotos.refreshFolders() }
    }

    private var isBusy: Bool { similarPhotos.isFindingSimilarPhotos || session.isCleaning }

    private func note(for status: PhotoFolderStatus) -> String? {
        switch status {
        case .searched: nil
        case .missing: loc("Not found. Is the drive connected?")
        case .ignored: loc("On your ignore list, not searched")
        case .offLimits: loc("MacGlanz does not search this place")
        }
    }
}

/// One similar-photo row: a checkbox to mark the copy for the Trash, its size, dimensions and path.
private struct SimilarPhotoRow: View {
    @Environment(PathsModel.self) private var paths
    @Environment(SimilarPhotosModel.self) private var similarPhotos
    let photo: SimilarPhoto

    var body: some View {
        HStack(spacing: 10) {
            Toggle(
                loc("Move to Trash"),
                isOn: Binding(
                    get: { similarPhotos.isSimilarPhotoMarked(photo) },
                    set: { _ in similarPhotos.toggleSimilarPhotoMark(photo) }
                )
            )
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(photo.iCloudPlaceholder || similarPhotos.isSimilarPhotoKept(photo))
            VStack(alignment: .leading, spacing: 2) {
                Text(photo.path)
                    .font(.callout.monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
                let live = photo.livePhotoCompanion.map { _ in " · Live Photo" } ?? ""
                Text("\(photo.width)×\(photo.height) · \(photo.size.byteString)\(live)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                SharedSpaceNote(size: photo.size, freeable: photo.freeableSize)
            }
            if similarPhotos.isSimilarPhotoKept(photo) {
                Spacer(minLength: 8)
                Label(loc("Kept"), systemImage: "checkmark.seal.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
            }
        }
        .contextMenu {
            Button(loc("Reveal in Finder")) { paths.revealPath(URL(filePath: photo.path)) }
        }
    }
}

private struct DuplicateRow: View {
    @Environment(PathsModel.self) private var paths
    @Environment(DuplicatesModel.self) private var duplicates
    let group: DuplicateGroup
    let path: URL

    private var isKept: Bool { PathMath.path(of: duplicates.duplicateKeeper(of: group)) == PathMath.path(of: path) }

    var body: some View {
        HStack(spacing: 10) {
            Toggle(
                loc("Move to Trash"),
                isOn: Binding(
                    get: { duplicates.isDuplicateMarked(path, in: group) },
                    set: { _ in duplicates.toggleDuplicate(path, in: group) }
                )
            )
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(isKept)
            VStack(alignment: .leading, spacing: 2) {
                Text(paths.displayPath(path))
                    .lineLimit(1)
                    .truncationMode(.middle)
                SharedSpaceNote(size: group.size, freeable: group.freeableBytes(of: path))
            }
            Spacer(minLength: 8)
            if isKept {
                Label(loc("Kept"), systemImage: "checkmark.seal.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
            } else {
                Button(loc("Keep This")) { duplicates.keepDuplicate(path, in: group) }
                    .buttonStyle(.borderless)
                    .font(.caption)
            }
        }
        .contextMenu {
            Button(loc("Quick Look")) { duplicates.quickLookDuplicate(path) }
            Button(loc("Reveal in Finder")) { duplicates.revealDuplicate(path) }
        }
    }
}
