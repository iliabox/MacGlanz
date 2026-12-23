// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// Duplicates (SPEC-006): groups of identical files. One copy of each always stays and can never
/// be marked; nothing is marked after a search until the person marks copies by hand or with
/// the bulk buttons. Marked copies go to the Trash together.
struct DuplicatesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(
                title: loc("Duplicates"),
                subtitle: loc("Files with exactly the same content. One copy of each always stays.")
            ) {
                Button(loc("Find Duplicates"), systemImage: "doc.on.doc") { model.duplicates.startFindingDuplicates() }
                    .buttonStyle(.glassProminent)
                    .disabled(model.duplicates.isFindingDuplicates || model.isCleaning)
            }
            CleanResultBanner()
            content
            if !model.duplicates.duplicateWarnings.isEmpty {
                Label(loc("Some files could not be read."), systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if model.duplicates.duplicatePhase == .ready, !model.duplicates.duplicateGroups.isEmpty {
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
                subtitle: loc(
                    "Near-identical photos in ~/Pictures, except your Photos library. One photo of each group always stays."
                )
            ) {
                Button(loc("Find Similar Photos"), systemImage: "photo.on.rectangle.angled") {
                    Task { await model.similarPhotos.findSimilarPhotos() }
                }
                .buttonStyle(.glass)
                .disabled(model.similarPhotos.isFindingSimilarPhotos || model.isCleaning)
            }
            if case .ready = model.similarPhotos.state.phase, !model.similarPhotos.similarPhotoGroups.isEmpty {
                List {
                    ForEach(model.similarPhotos.similarPhotoGroups) { group in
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
                    Text(loc("\(model.similarPhotos.similarPhotosToMoveCount) marked"))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(model.moveFilesActionTitle) { model.similarPhotos.requestMoveSimilarPhotosToTrash() }
                        .buttonStyle(.glassProminent)
                        .disabled(model.similarPhotos.similarPhotosToMoveCount == 0 || model.isCleaning || model.isScanning)
                }
            } else if case .ready = model.similarPhotos.state.phase {
                ContentUnavailableView(loc("No similar photos found."), systemImage: "checkmark.circle")
            }
            if !model.similarPhotos.similarPhotoPlaceholders.isEmpty {
                let skipped = model.similarPhotos.similarPhotoPlaceholders.count
                Label(loc("\(skipped) iCloud-only photos were not downloaded and were not compared."),
                      systemImage: "icloud.and.arrow.down")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !model.similarPhotos.similarPhotoWarnings.isEmpty {
                Label(loc("Some photos could not be read."), systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.duplicates.duplicatePhase {
        case .idle:
            ContentUnavailableView {
                Label(loc("Find duplicate files"), systemImage: "doc.on.doc")
            } description: {
                Text(loc("MacGlanz compares the contents of files from 1 MB in your home folder, except Library. Nothing is changed."))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .searching(let progress):
            ProgressView(value: progress) { Text(loc("Comparing files…")) }
                .frame(maxWidth: 360)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready where model.duplicates.duplicateGroups.isEmpty:
            ContentUnavailableView(loc("No duplicates found."), systemImage: "checkmark.circle")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready:
            List {
                ForEach(model.duplicates.duplicateGroups) { group in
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
            Button(loc("Select All Except One Copy")) { model.duplicates.selectAllDuplicatesExceptKeepers() }
                .disabled(
                    model.duplicates.duplicatesToMoveCount == model.duplicates.markableDuplicatesCount
                        || model.isCleaning || model.isScanning
                )
            Button(loc("Deselect All")) { model.duplicates.deselectAllDuplicates() }
                .disabled(model.duplicates.duplicatesToMoveCount == 0 || model.isCleaning || model.isScanning)
            Text(loc("\(model.duplicates.duplicatesToMoveCount) marked · \(model.duplicates.duplicatesToMoveSize.byteString)"))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Spacer()
            Button(model.moveFilesActionTitle) { model.duplicates.requestMoveDuplicatesToTrash() }
                .buttonStyle(.glassProminent)
                .disabled(model.duplicates.duplicatesToMoveCount == 0 || model.isCleaning || model.isScanning)
        }
    }
}

/// One similar-photo row: a checkbox to mark the copy for the Trash, its size, dimensions and path.
private struct SimilarPhotoRow: View {
    @Environment(AppModel.self) private var model
    let photo: SimilarPhoto

    var body: some View {
        HStack(spacing: 10) {
            Toggle(
                loc("Move to Trash"),
                isOn: Binding(
                    get: { model.similarPhotos.isSimilarPhotoMarked(photo) },
                    set: { _ in model.similarPhotos.toggleSimilarPhotoMark(photo) }
                )
            )
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(photo.iCloudPlaceholder || model.similarPhotos.isSimilarPhotoKept(photo))
            VStack(alignment: .leading, spacing: 2) {
                Text(photo.path)
                    .font(.callout.monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
                let live = photo.livePhotoCompanion.map { _ in " · Live Photo" } ?? ""
                Text("\(photo.width)×\(photo.height) · \(photo.size.byteString)\(live)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if model.similarPhotos.isSimilarPhotoKept(photo) {
                Spacer(minLength: 8)
                Label(loc("Kept"), systemImage: "checkmark.seal.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
            }
        }
        .contextMenu {
            Button(loc("Reveal in Finder")) { model.revealPath(URL(filePath: photo.path)) }
        }
    }
}

private struct DuplicateRow: View {
    @Environment(AppModel.self) private var model
    let group: DuplicateGroup
    let path: URL

    private var isKept: Bool { PathMath.path(of: model.duplicates.duplicateKeeper(of: group)) == PathMath.path(of: path) }

    var body: some View {
        HStack(spacing: 10) {
            Toggle(
                loc("Move to Trash"),
                isOn: Binding(
                    get: { model.duplicates.isDuplicateMarked(path, in: group) },
                    set: { _ in model.duplicates.toggleDuplicate(path, in: group) }
                )
            )
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(isKept)
            Text(model.displayPath(path))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            if isKept {
                Label(loc("Kept"), systemImage: "checkmark.seal.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
            } else {
                Button(loc("Keep This")) { model.duplicates.keepDuplicate(path, in: group) }
                    .buttonStyle(.borderless)
                    .font(.caption)
            }
        }
        .contextMenu {
            Button(loc("Quick Look")) { model.duplicates.quickLookDuplicate(path) }
            Button(loc("Reveal in Finder")) { model.duplicates.revealDuplicate(path) }
        }
    }
}
