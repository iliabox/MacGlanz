// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// Applications (SPEC-007): installed apps with their leftovers, and leftovers of removed apps.
struct ApplicationsView: View {
    private enum Tab: Hashable {
        case installed
        case leftovers
        case loginItems
    }

    @State private var tab = Tab.installed

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(
                title: loc("Applications"),
                subtitle: loc("Uninstall apps together with their caches, preferences and support files.")
            ) {
                Picker(loc("View"), selection: $tab) {
                    Text(loc("Installed")).tag(Tab.installed)
                    Text(loc("Leftovers")).tag(Tab.leftovers)
                    Text(loc("Login Items")).tag(Tab.loginItems)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            CleanResultBanner()
            switch tab {
            case .installed: InstalledAppsView()
            case .leftovers: OrphansView()
            case .loginItems: LoginItemsView()
            }
        }
        .padding(24)
    }
}

/// The app list and the selected app's detail panel.
private struct InstalledAppsView: View {
    @Environment(ApplicationsModel.self) private var applications

    var body: some View {
        @Bindable var applications = self.applications
        Group {
            if !applications.hasLoadedApps {
                LoadingView(title: loc("Reading installed apps…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if applications.apps.isEmpty {
                ContentUnavailableView {
                    Label(loc("No apps found"), systemImage: "square.grid.2x2")
                } description: {
                    Text(loc("MacGlanz looks in /Applications and ~/Applications."))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(alignment: .top, spacing: 16) {
                    List(selection: appSelectionBinding) {
                        ForEach(applications.apps) { app in
                            AppRow(app: app)
                                .tag(app.id)
                        }
                    }
                    .listStyle(.inset)
                    .scrollContentBackground(.hidden)
                    .card(padding: 6)
                    if let app = applications.selectedApp {
                        AppDetailPanel(app: app)
                            .frame(width: 300)
                    }
                }
            }
        }
        .task { await applications.loadAppsIfNeeded() }
        .task(id: applications.selectedAppID) { await applications.loadSelectedAppLeftovers() }
    }

    /// Writing `selectedAppID` straight from the list's selection delegate reloads the list
    /// reentrantly (AppKit: "reentrant operation in its NSTableView delegate"), so the model
    /// write is deferred to the next runloop turn.
    private var appSelectionBinding: Binding<InstalledApp.ID?> {
        Binding(
            get: { applications.selectedAppID },
            set: { newID in DispatchQueue.main.async { applications.selectedAppID = newID } }
        )
    }
}

struct AppRow: View {
    let app: InstalledApp

    private var lastOpened: String {
        guard let lastUsed = app.lastUsed else { return loc("Last opened: unknown") }
        return loc("Last opened \(lastUsed.formatted(.relative(presentation: .named)))")
    }

    var body: some View {
        HStack(spacing: 12) {
            AppIconTile(app: app)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Text(lastOpened)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if app.isUnused {
                Text(loc("Unused"))
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .foregroundStyle(.orange)
                    .background(.orange.opacity(0.15), in: .capsule)
            }
            Text(app.size.byteString)
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .frame(minWidth: 64, alignment: .trailing)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

struct AppDetailPanel: View {
    @Environment(CleanSession.self) private var session
    @Environment(ApplicationsModel.self) private var applications
    let app: InstalledApp

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                AppIconTile(app: app, side: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name)
                        .font(.title3.bold())
                    Text(loc("Version \(app.version)"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if app.path == nil {
                SampleParts(app: app)
            } else {
                RealParts(app: app)
            }
            actions
        }
        .card(padding: 22)
    }

    @ViewBuilder
    private var actions: some View {
        if app.isReadOnly {
            Label(loc("Part of macOS or made by Apple: MacGlanz does not uninstall it."), systemImage: "lock.fill")
                .font(.callout)
                .foregroundStyle(.secondary)
        } else {
            // The running state is not observable, so it is read again every second.
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                VStack(spacing: 10) {
                    if applications.isSelectedAppRunning {
                        Label(loc("Quit the app before uninstalling it."), systemImage: "exclamationmark.circle")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Button {
                            applications.quitSelectedApp()
                        } label: {
                            Text(loc("Quit App")).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                    }
                    Button(role: .destructive) {
                        applications.requestUninstall()
                    } label: {
                        Text(session.isDryRun ? loc("Check") : loc("Uninstall")).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.red)
                    .controlSize(.large)
                    .disabled(app.path != nil && !applications.canUninstallSelectedApp)
                }
            }
        }
    }
}

/// The app bundle and every leftover found, each with a checkbox.
private struct RealParts: View {
    @Environment(PathsModel.self) private var paths
    @Environment(ApplicationsModel.self) private var applications
    let app: InstalledApp

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            row(title: loc("Application"), detail: nil, note: nil, sizes: DiskSizes(onDisk: app.size, freeable: app.freeableSize)) {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tint)
            }
            ForEach(applications.selectedAppLeftovers) { leftover in
                Divider()
                row(
                    title: leftover.path.lastPathComponent, detail: paths.displayPath(leftover.path),
                    note: note(for: leftover), sizes: DiskSizes(onDisk: leftover.size, freeable: leftover.freeableSize)
                ) {
                    Toggle(
                        loc("Move to Trash"),
                        isOn: Binding(
                            get: { applications.isLeftoverChecked(leftover) },
                            set: { _ in applications.toggleLeftover(leftover) }
                        )
                    )
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .disabled(app.isReadOnly)
                }
                .contextMenu {
                    Button(loc("Reveal in Finder")) { paths.revealPath(leftover.path) }
                }
            }
            Divider()
            HStack {
                Text(loc("Total"))
                Spacer()
                Text(applications.uninstallSize.byteString)
            }
            .font(.callout.bold())
            .padding(.top, 10)
        }
    }

    /// Why a leftover starts unchecked.
    private func note(for leftover: Leftover) -> String? {
        if let other = leftover.sharedWith { return loc("Also used by \(paths.displayPath(other))") }
        return leftover.match == .name ? loc("Found by name only, so check it is this app's") : nil
    }

    private func row(
        title: String, detail: String?, note: String?, sizes: DiskSizes, @ViewBuilder mark: () -> some View
    ) -> some View {
        HStack(spacing: 8) {
            mark()
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let detail {
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if let note {
                    Text(note)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SharedSpaceNote(size: sizes.onDisk, freeable: sizes.freeable)
            }
            Spacer()
            Text(sizes.onDisk.byteString)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .font(.callout)
        .padding(.vertical, 6)
        .help(detail ?? "")
    }
}

/// Previews only: a sample split of the app's size.
private struct SampleParts: View {
    let app: InstalledApp

    var body: some View {
        VStack(spacing: 0) {
            ForEach(app.components) { part in
                Divider()
                HStack {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.tint)
                    Text(part.title)
                    Spacer()
                    Text(part.size.byteString)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .font(.callout)
                .padding(.vertical, 8)
            }
            Divider()
            HStack {
                Text(loc("Total"))
                Spacer()
                Text(app.size.byteString)
            }
            .font(.callout.bold())
            .padding(.top, 10)
        }
    }
}
