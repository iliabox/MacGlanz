// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// Home screen (REQ-UI-08): scan hero, storage overview, shortcuts to modules.
struct SmartScanView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScanHeroCard()
                if model.diskHistory.changesSummary != nil {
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
    @Environment(AppModel.self) private var model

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
                if case let .finished(reclaimable) = model.scanPhase, reclaimable > 0 {
                    HStack(spacing: 10) {
                        Button(cleanTitle) { model.cleanup.requestCleanJunk() }
                            .buttonStyle(.glassProminent)
                        Button(loc("Review Details")) { model.selection = .cleanup }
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
        let size = model.cleanup.selectedJunkSize.byteString
        return model.isDryRun ? loc("Check \(size)") : loc("Clean \(size)")
    }

    private var kicker: String {
        switch model.scanPhase {
        case .idle: loc("Not scanned yet")
        case .scanning: loc("Scanning")
        case .finished: loc("Scan complete")
        }
    }

    private var title: String {
        switch model.scanPhase {
        case .idle: loc("Let’s see what’s taking up space")
        case .scanning: loc("Checking caches, large files and apps…")
        case .finished(let reclaimable): loc("You can free up \(reclaimable.byteString)")
        }
    }

    private var message: String {
        switch model.scanPhase {
        case .idle:
            loc("Smart Scan finds system junk, large files and apps you don’t use. Nothing is removed without your confirmation.")
        case .scanning:
            loc("MacGlanz only reads data while scanning.")
        case .finished:
            loc("Large files and apps are never cleaned automatically. Review them separately.")
        }
    }
}

/// The big round Liquid Glass scan button with a progress ring.
struct ScanButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            Circle()
                .stroke(.fill.tertiary, lineWidth: 8)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(.tint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Button {
                if model.isScanning {
                    model.stopScan()
                } else {
                    model.startScan()
                }
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: model.isScanning ? "stop.fill" : "magnifyingglass")
                        .font(.title2.weight(.semibold))
                    Text(model.isScanning ? loc("Stop") : loc("Scan"))
                        .font(.headline)
                }
                .frame(width: 96, height: 96)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .accessibilityLabel(model.isScanning ? loc("Stop Scan") : loc("Run Smart Scan"))
        }
        .frame(width: 148, height: 148)
    }

    private var progress: Double {
        switch model.scanPhase {
        case .idle: 0
        case .scanning(let progress): progress
        case .finished: 1
        }
    }
}

struct StorageCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(loc("Storage"))
                    .font(.headline)
                Spacer()
                Text(loc("\(model.disk.usedSpace.byteString) used · \(model.disk.freeSpace.byteString) available"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            // Real categories after a scan, the preview segments before it: the bar and the
            // legend are always shown, never a plain gray track.
            StorageBar(segments: model.disk.effectiveStorage, capacity: model.disk.diskCapacity)
            StorageLegend(segments: model.disk.effectiveStorage, free: model.disk.freeSpace)
        }
        .card(padding: 22)
    }
}

struct SummaryTiles: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Grid(horizontalSpacing: 18) {
            GridRow {
                tile(.cleanup, value: model.cleanup.totalJunkSize.byteString, caption: loc("Caches, logs and leftover updates"))
                let files = model.largeFiles.files.count
                tile(.storage, value: model.largeFiles.totalFilesSize.byteString, caption: loc("\(files) files to review"))
                tile(.applications, value: loc("\(model.applications.unusedAppsCount) of \(model.applications.apps.count)"),
                     caption: loc("not opened for 3+ months"))
            }
        }
    }

    private func tile(_ section: AppSection, value: String, caption: String) -> some View {
        Button {
            model.selection = section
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
