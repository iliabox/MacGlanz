// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// Home screen (REQ-UI-08): scan hero, storage overview, shortcuts to modules.
struct SmartScanView: View {
    @Environment(DiskHistoryModel.self) private var diskHistory

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScanHeroCard()
                if diskHistory.changesSummary != nil {
                    ChangesSummaryLine()
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
                StorageCard()
                SummaryTiles()
            }
            .padding(24)
        }
    }
}

struct ScanHeroCard: View {
    @Environment(CleanSession.self) private var session
    @Environment(ScanModel.self) private var smartScan
    @Environment(Navigation.self) private var navigation
    @Environment(CleanupModel.self) private var cleanup
    @Environment(LargeFilesModel.self) private var largeFiles
    private let edition = EditionFeatures()

    var body: some View {
        HStack(spacing: 32) {
            VStack(alignment: .leading, spacing: 8) {
                Text(kicker)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tint)
                Text(title)
                    .font(.largeTitle.bold())
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 480, alignment: .leading)
                if !edition.cleansJunk, case .finished = smartScan.scanPhase, !largeFiles.files.isEmpty {
                    Button(loc("Review Details")) { navigation.selection = .storage }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                        .padding(.top, 8)
                }
                if edition.cleansJunk, case let .finished(reclaimable) = smartScan.scanPhase, reclaimable > 0 {
                    HStack(spacing: 10) {
                        Button(cleanTitle) { cleanup.requestCleanJunk() }
                            .buttonStyle(.glassProminent)
                        Button(loc("Review Details")) { navigation.selection = .cleanup }
                            .buttonStyle(.glass)
                    }
                    .controlSize(.large)
                    .padding(.top, 8)
                }
            }
            Spacer(minLength: 0)
            ScanButton()
        }
        .card(padding: 28)
    }

    /// "Clean 4 GB", or "Check 4 GB" in dry-run mode.
    private var cleanTitle: String {
        let size = cleanup.selectedJunkSize.byteString
        return session.isDryRun ? loc("Check \(size)") : loc("Clean \(size)")
    }

    private var kicker: String {
        switch smartScan.scanPhase {
        case .idle: loc("Not scanned yet")
        case .scanning: loc("Scanning")
        case .finished: loc("Scan complete")
        }
    }

    private var title: String {
        switch smartScan.scanPhase {
        case .idle: return loc("Let’s see what’s taking up space")
        case .scanning:
            if edition.cleansJunk { return loc("Checking caches, large files and apps…") }
            return loc("Looking for large files…")
        case .finished(let reclaimable):
            if edition.cleansJunk { return loc("You can free up \(reclaimable.byteString)") }
            return loc("\(largeFiles.files.count) files to review")
        }
    }

    private var message: String {
        switch smartScan.scanPhase {
        case .idle:
            if edition.cleansJunk {
                return loc("""
                    Smart Scan finds system junk, large files and apps you don’t use. \
                    Nothing is removed without your confirmation.
                    """)
            }
            return loc("""
                Smart Scan finds large and old files in the folders you choose. \
                Nothing is removed without your confirmation.
                """)
        case .scanning:
            return loc("\(BuildFlavor.appName) only reads data while scanning.")
        case .finished:
            if edition.cleansJunk { return loc("Large files and apps are never cleaned automatically. Review them separately.") }
            return loc("Nothing is removed without your confirmation.")
        }
    }
}

/// The big round Liquid Glass scan button with a progress ring.
struct ScanButton: View {
    @Environment(CleanSession.self) private var session
    @Environment(ScanModel.self) private var smartScan

    var body: some View {
        ZStack {
            Circle()
                .stroke(.fill.tertiary, lineWidth: 8)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(.tint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Button {
                if session.isScanning {
                    smartScan.stopScan()
                } else {
                    smartScan.startScan()
                }
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: session.isScanning ? "stop.fill" : "magnifyingglass")
                        .font(.title2.weight(.semibold))
                    Text(session.isScanning ? loc("Stop") : loc("Scan"))
                        .font(.headline)
                }
                .frame(width: 96, height: 96)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .accessibilityLabel(session.isScanning ? loc("Stop Scan") : loc("Run Smart Scan"))
        }
        .frame(width: 148, height: 148)
    }

    private var progress: Double {
        switch smartScan.scanPhase {
        case .idle: 0
        case .scanning(let progress): progress
        case .finished: 1
        }
    }
}

struct StorageCard: View {
    @Environment(DiskUsageModel.self) private var disk

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(loc("Storage"))
                    .font(.headline)
                Spacer()
                if disk.isKnown {
                    Text(loc("\(disk.usedSpace.byteString) used · \(disk.freeSpace.byteString) available"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            // Real categories after a scan, one "Used" segment before it.
            StorageBar(segments: disk.effectiveStorage, capacity: disk.diskCapacity)
            if disk.isKnown {
                StorageLegend(segments: disk.effectiveStorage, free: disk.freeSpace)
            }
            if disk.isMeasuringStorage {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(loc("Calculating categories…"))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
            }
            if disk.effectiveStorage.contains(where: { $0.access != .full }) {
                StorageAccessNote()
            }
        }
        .card(padding: 22)
    }
}

/// Under the storage bar when a folder could not be read, with the way to allow it: Full Disk
/// Access, or in the App Store edition choosing the folder.
private struct StorageAccessNote: View {
    @Environment(FoldersModel.self) private var folders
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: 10) {
            Text(loc("What \(BuildFlavor.appName) cannot read is counted in Other."))
                .font(.caption)
                .foregroundStyle(.secondary)
            Button(folders.hasFolderGrants ? loc("Add Folder…") : loc("Open Privacy Settings")) {
                if folders.hasFolderGrants {
                    FolderPicker.choose(for: folders)
                } else if let url = OnboardingSheet.fullDiskAccessURL {
                    openURL(url)
                }
            }
            .buttonStyle(.glass)
            .controlSize(.small)
        }
    }
}

struct SummaryTiles: View {
    @Environment(Navigation.self) private var navigation
    @Environment(CleanupModel.self) private var cleanup
    @Environment(LargeFilesModel.self) private var largeFiles
    @Environment(ApplicationsModel.self) private var applications

    var body: some View {
        Grid(horizontalSpacing: 18) {
            GridRow {
                ForEach(EditionFeatures().summarySections) { section in
                    tile(section, value: value(of: section), caption: caption(of: section))
                }
            }
        }
    }

    private func value(of section: AppSection) -> String {
        switch section {
        case .cleanup: cleanup.totalJunkSize.byteString
        case .storage: largeFiles.totalFilesSize.byteString
        default: loc("\(applications.unusedAppsCount) of \(applications.apps.count)")
        }
    }

    private func caption(of section: AppSection) -> String {
        switch section {
        case .cleanup: loc("Caches, logs and leftover updates")
        case .storage: loc("\(largeFiles.files.count) files to review")
        default: ApplicationsModel.unusedCaption
        }
    }

    private func tile(_ section: AppSection, value: String, caption: String) -> some View {
        Button {
            navigation.selection = section
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                SymbolTile(symbol: section.symbol, tint: .accentColor)
                Text(section.title)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
                Text(value)
                    .font(.title2.bold())
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .card(padding: 18)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
