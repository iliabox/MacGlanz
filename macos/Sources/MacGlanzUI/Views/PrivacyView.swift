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
    @Environment(PrivacyModel.self) private var privacy

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(loc("Recent apps and documents appear in the Apple menu and in Finder. Clearing them changes macOS settings directly — ")
                 + loc("it does not go through the Trash and cannot be undone."))
                .lineLimit(4)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 560, alignment: .leading)
            if let error = privacy.recentItemsError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .font(.callout)
            }
            HStack {
                Button(loc("Clear Recent Items"), role: .destructive) { privacy.requestClearRecentItems() }
                    .buttonStyle(.glass)
                    .disabled(!privacy.canClearRecentItems)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Browser data (REQ-PRV-01/02).
struct BrowserDataView: View {
    @Environment(CleanSession.self) private var session
    @Environment(PrivacyModel.self) private var privacy

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let data = privacy.browserData {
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
                LoadingView(title: loc("Looking for browser data…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { await privacy.loadBrowserData() }
    }

    private var footer: some View {
        HStack {
            if !privacy.runningBrowsersWithCheckedData.isEmpty {
                Label(loc("Quit the browser first: its files are in use while it runs."), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .font(.callout)
            }
            Spacer(minLength: 12)
            Button(session.cleanTitle(size: privacy.browserDataToClearSize.byteString)) {
                privacy.requestClearBrowserData()
            }
            .buttonStyle(.glassProminent)
            .disabled(
                privacy.browserDataToClearSize == 0 || !privacy.runningBrowsersWithCheckedData.isEmpty
                    || session.isCleaning
            )
        }
    }
}

private struct BrowserCard: View {
    @Environment(PrivacyModel.self) private var privacy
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
                    if privacy.isBrowserRunning(data.browser) {
                        Button(loc("Quit \(data.browser.name)")) { privacy.quitBrowser(data.browser) }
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
                get: { privacy.isBrowserDataChecked(data.browser, item.kind) },
                set: { _ in privacy.toggleBrowserData(data.browser, item.kind) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(item.kind))
                    SharedSpaceNote(size: item.size, freeable: item.freeableSize)
                }
            }
            .disabled(item.files.isEmpty)
            Spacer(minLength: 12)
            if item.needsFullDiskAccess {
                Button(loc("Needs Full Disk Access")) {
                    if let url = Self.fullDiskAccessURL { openURL(url) }
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .help(loc("macOS opens Privacy & Security: click “Full Disk Access” in the list there."))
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
