// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// Applications (SPEC-007): installed apps with their leftovers, and leftovers of removed apps.
struct ApplicationsView: View {
    private enum Tab: Hashable {
        case installed
        case leftovers
        case loginItems
    }

    @Environment(AppModel.self) private var model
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
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var applications = model.applications
        Group {
            if !model.applications.hasLoadedApps {
                ProgressView(loc("Reading installed apps…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.applications.apps.isEmpty {
                ContentUnavailableView {
                    Label(loc("No apps found"), systemImage: "square.grid.2x2")
                } description: {
                    Text(loc("MacGlanz looks in /Applications and ~/Applications."))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(alignment: .top, spacing: 16) {
                    List(selection: appSelectionBinding) {
                        ForEach(model.applications.apps) { app in
                            AppRow(app: app)
                                .tag(app.id)
                        }
                    }
                    .listStyle(.inset)
                    .scrollContentBackground(.hidden)
                    .card(padding: 6)
                    if let app = model.applications.selectedApp {
                        AppDetailPanel(app: app)
                            .frame(width: 300)
                    }
                }
            }
        }
        .task { await model.applications.loadAppsIfNeeded() }
        .task(id: model.applications.selectedAppID) { await model.applications.loadSelectedAppLeftovers() }
    }

    /// Writing `selectedAppID` straight from the list's selection delegate reloads the list
    /// reentrantly (AppKit: "reentrant operation in its NSTableView delegate"), so the model
    /// write is deferred to the next runloop turn.
    private var appSelectionBinding: Binding<InstalledApp.ID?> {
        Binding(
            get: { model.applications.selectedAppID },
            set: { newID in DispatchQueue.main.async { model.applications.selectedAppID = newID } }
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
    @Environment(AppModel.self) private var model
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
                    if model.applications.isSelectedAppRunning {
                        Label(loc("Quit the app before uninstalling it."), systemImage: "exclamationmark.circle")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Button {
                            model.applications.quitSelectedApp()
                        } label: {
                            Text(loc("Quit App")).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                    }
                    Button(role: .destructive) {
                        model.applications.requestUninstall()
                    } label: {
                        Text(model.isDryRun ? loc("Check") : loc("Uninstall")).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.red)
                    .controlSize(.large)
                    .disabled(app.path != nil && !model.applications.canUninstallSelectedApp)
                }
            }
        }
    }
}

/// The app bundle and every leftover found, each with a checkbox (owner decision 7A).
private struct RealParts: View {
    @Environment(AppModel.self) private var model
    let app: InstalledApp

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            row(title: loc("Application"), detail: nil, size: app.size) {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tint)
            }
            ForEach(model.applications.selectedAppLeftovers) { leftover in
                Divider()
                row(title: leftover.path.lastPathComponent, detail: model.displayPath(leftover.path), size: leftover.size) {
                    Toggle(
                        loc("Move to Trash"),
                        isOn: Binding(
                            get: { model.applications.isLeftoverChecked(leftover) },
                            set: { _ in model.applications.toggleLeftover(leftover) }
                        )
                    )
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .disabled(app.isReadOnly)
                }
                .contextMenu {
                    Button(loc("Reveal in Finder")) { model.revealPath(leftover.path) }
                }
            }
            Divider()
            HStack {
                Text(loc("Total"))
                Spacer()
                Text(model.applications.uninstallSize.byteString)
            }
            .font(.callout.bold())
            .padding(.top, 10)
        }
    }

    private func row(title: String, detail: String?, size: Int64, @ViewBuilder mark: () -> some View) -> some View {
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
            }
            Spacer()
            Text(size.byteString)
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
