// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// Privacy (SPEC-009): browser data and the permissions audit, one tab each.
struct PrivacyView: View {
    private enum Tab: Hashable {
        case browserData
        case recentItems
        case permissions
    }

    @State private var tab = Tab.browserData

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(
                title: loc("Privacy"),
                subtitle: loc("See and remove traces browsers keep. Everything goes to the Trash first.")
            ) {
                Picker(loc("View"), selection: $tab) {
                    Text(loc("Browser Data")).tag(Tab.browserData)
                    Text(loc("Recent Items")).tag(Tab.recentItems)
                    Text(loc("Permissions")).tag(Tab.permissions)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            CleanResultBanner()
            switch tab {
            case .browserData: BrowserDataView()
            case .recentItems: RecentItemsView()
            case .permissions: PermissionsView()
            }
        }
        .padding(24)
    }
}

/// Recent items (REQ-PRV-03): a warning and one button; clearing cannot be undone.
struct RecentItemsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(loc("Recent apps and documents appear in the Apple menu and in Finder. Clearing them changes macOS settings directly — ")
                 + loc("it does not go through the Trash and cannot be undone."))
                .lineLimit(4)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 560, alignment: .leading)
            if let error = model.privacy.recentItemsError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .font(.callout)
            }
            HStack {
                Button(loc("Clear Recent Items"), role: .destructive) { model.privacy.requestClearRecentItems() }
                    .buttonStyle(.glass)
                    .disabled(!model.privacy.canClearRecentItems)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Browser data (REQ-PRV-01/02, owner decision 1A).
struct BrowserDataView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let data = model.privacy.browserData {
                if data.isEmpty {
                    ContentUnavailableView(loc("No supported browser is installed."), systemImage: "globe")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(spacing: 12) {
                            ForEach(data) { BrowserCard(data: $0) }
                        }
                    }
                    footer
                }
            } else {
                ProgressView(loc("Looking for browser data…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { await model.privacy.loadBrowserData() }
    }

    private var footer: some View {
        HStack {
            if !model.privacy.runningBrowsersWithCheckedData.isEmpty {
                Label(loc("Quit the browser first: its files are in use while it runs."), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .font(.callout)
            }
            Spacer(minLength: 12)
            Button(model.cleanActionTitle(dryRun: model.isDryRun) + " " + model.privacy.browserDataToClearSize.byteString) {
                model.privacy.requestClearBrowserData()
            }
            .buttonStyle(.glassProminent)
            .disabled(
                model.privacy.browserDataToClearSize == 0 || !model.privacy.runningBrowsersWithCheckedData.isEmpty
                    || model.isCleaning
            )
        }
    }
}

private struct BrowserCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let data: BrowserData

    private static let fullDiskAccessURL = URL(
        string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles"
    )

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(verbatim: data.browser.name).font(.headline)
                Spacer()
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    if model.privacy.isBrowserRunning(data.browser) {
                        Button(loc("Quit \(data.browser.name)")) { model.privacy.quitBrowser(data.browser) }
                            .buttonStyle(.glass)
                    }
                }
            }
            ForEach(data.items) { item in
                row(item)
            }
            if let note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14)
    }

    private func row(_ item: BrowserDataItem) -> some View {
        HStack {
            Toggle(isOn: Binding(
                get: { model.privacy.isBrowserDataChecked(data.browser, item.kind) },
                set: { _ in model.privacy.toggleBrowserData(data.browser, item.kind) }
            )) {
                Text(title(item.kind))
            }
            .disabled(item.files.isEmpty)
            Spacer(minLength: 12)
            if item.needsFullDiskAccess {
                Button(loc("Needs Full Disk Access")) {
                    if let url = Self.fullDiskAccessURL { openURL(url) }
                }
                .buttonStyle(.borderless)
                .font(.caption)
            } else {
                Text(item.files.isEmpty ? loc("Nothing found") : item.size.byteString)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func title(_ kind: BrowserDataKind) -> String {
        switch kind {
        case .cache: loc("Cache")
        case .history: loc("History")
        case .cookies: loc("Cookies (signs you out of websites)")
        }
    }

    private var note: String? {
        switch data.browser {
        case .safari: loc("Safari keeps its cookies in a protected place: clear them in Safari Settings → Privacy.")
        case .firefox: loc("Firefox keeps history and bookmarks in one file, so its history is cleared in Firefox itself.")
        case .chrome, .edge: nil
        }
    }
}
