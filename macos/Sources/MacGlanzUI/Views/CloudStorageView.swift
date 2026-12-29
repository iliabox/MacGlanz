// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import SwiftUI

/// The Cloud Storage screen (SPEC-018): what the cloud-sync folders occupy locally, which files
/// are online-only, and, for iCloud Drive, a per-item "Evict download" that goes through the OS (`brctl evict`).
/// The analysis is read-only; nothing is evicted automatically. The App Store edition has no
/// eviction (SPEC-023).
public struct CloudStorageView: View {
    @Environment(CloudModel.self) private var cloud
    private let edition: EditionFeatures

    public init(edition: EditionFeatures = EditionFeatures()) {
        self.edition = edition
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let report = cloud.cloudReport {
                    if report.folders.isEmpty && report.unreadable.isEmpty {
                        Text(edition.noCloudFoldersText)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(report.folders, id: \.path) { folder in
                        folderCard(folder)
                    }
                    ForEach(report.unreadable, id: \.self) { path in
                        Label(loc("Not accessible without permission:"), systemImage: "lock")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(path).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                } else if cloud.isCloudAnalysisRunning {
                    LoadingView(title: loc("Reading cloud folders…"))
                }
                if let error = cloud.cloudEvictError {
                    Text(error).foregroundStyle(.red).font(.caption)
                }
            }
            .padding()
        }
        .navigationTitle(AppSection.cloud.title)
        .task {
            if cloud.cloudReport == nil {
                await cloud.runCloudStorageAnalysis()
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(loc("Analyze again")) {
                Task { await cloud.runCloudStorageAnalysis() }
            }
            Text(edition.cloudExplanation)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func folderCard(_ folder: CloudFolderReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(folder.provider).font(.headline)
            Text(folder.path).font(.caption.monospaced()).foregroundStyle(.secondary)
            Grid(alignment: .leading) {
                GridRow {
                    Text(loc("Local")).foregroundStyle(.secondary)
                    Text(folder.localBytes.byteString)
                    Text(loc("Online-only")).foregroundStyle(.secondary)
                    Text(folder.onlineOnlyBytes.byteString)
                }
                GridRow {
                    Text(loc("Files")).foregroundStyle(.secondary)
                    Text("\(folder.fileCount)")
                    if edition.offersEviction(in: folder) {
                        Text(loc("Reclaimable if evicted (estimate)")).foregroundStyle(.secondary)
                        Text(folder.reclaimableBytes.byteString)
                    }
                }
            }
            .font(.callout)
            if !folder.subfolders.isEmpty {
                DisclosureGroup(loc("By folder")) {
                    ForEach(folder.subfolders, id: \.name) { sub in
                        HStack {
                            Text(sub.name).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text("\(sub.localBytes.byteString) · \(sub.onlineOnlyBytes.byteString) · \(sub.fileCount)")
                                .foregroundStyle(.secondary)
                        }
                        .font(.caption)
                    }
                }
            }
            if !folder.evictableItems.isEmpty {
                DisclosureGroup(loc("Downloaded files (largest first)")) {
                    ForEach(folder.evictableItems, id: \.path) { item in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(item.path).font(.caption.monospaced()).lineLimit(1).truncationMode(.middle)
                                Text(item.size.byteString).font(.caption2).foregroundStyle(.secondary)
                                if edition.offersEviction(in: folder) {
                                    SharedSpaceNote(size: item.size, freeable: item.freeableSize)
                                }
                            }
                            Spacer()
                            if edition.offersEviction(in: folder) {
                                Button(loc("Evict download")) {
                                    cloud.evictCloudItem(item)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }
            }
        }
        .padding()
        .background(.quinary)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
