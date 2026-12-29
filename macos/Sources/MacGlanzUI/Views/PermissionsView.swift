// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// Permissions audit (SPEC-009 REQ-PRV-04): which apps can use the camera,
/// microphone, contacts and the whole disk. Read only; each permission links to its page in
/// System Settings, where the person changes it.
struct PermissionsView: View {
    @Environment(PrivacyModel.self) private var privacy
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(loc("Apps that can use sensitive data. MacGlanz only shows them: change them in System Settings."))
                .font(.callout)
                .foregroundStyle(.secondary)
            content
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { pageButtons }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), alignment: .leading)], alignment: .leading) {
                    pageButtons
                }
            }
        }
        .task { await privacy.loadPermissions() }
    }

    private var pageButtons: some View {
        ForEach(PermissionPage.allCases, id: \.self) { page in
            Button(page.title, systemImage: page.symbol) {
                if let url = page.url { openURL(url) }
            }
            .buttonStyle(.glass)
            .fixedSize()
        }
    }

    @ViewBuilder private var content: some View {
        if let audit = privacy.permissionAudit {
            if let grants = audit.grants {
                if grants.isEmpty {
                    ContentUnavailableView(loc("No app holds these permissions."), systemImage: "hand.raised")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(grants) { PermissionRow(grant: $0) }
                        .listStyle(.inset)
                        .scrollContentBackground(.hidden)
                        .card(padding: 6)
                }
                if !audit.isComplete {
                    Text(loc("Full Disk Access grants could not be read; see them in System Settings."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                ContentUnavailableView(
                    loc("MacGlanz needs Full Disk Access to list permissions"), systemImage: "lock.shield",
                    description: Text(loc("macOS keeps this list private. You can still see each permission in System Settings."))
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            ProgressView(loc("Reading permissions…"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct PermissionRow: View {
    let grant: PermissionGrant

    var body: some View {
        HStack(spacing: 10) {
            Text(grant.name)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(grant.client)
            Spacer(minLength: 8)
            ForEach(grant.permissions, id: \.self) { permission in
                let page = PermissionPage(permission)
                Image(systemName: page.symbol)
                    .foregroundStyle(.secondary)
                    .help(page.title)
                    .accessibilityLabel(page.title)
            }
        }
        .padding(.vertical, 2)
    }
}

/// A privacy page in System Settings.
private enum PermissionPage: CaseIterable {
    case camera
    case microphone
    case contacts
    case location
    case fullDiskAccess

    init(_ permission: PrivacyPermission) {
        switch permission {
        case .camera: self = .camera
        case .microphone: self = .microphone
        case .contacts: self = .contacts
        case .fullDiskAccess: self = .fullDiskAccess
        }
    }

    var title: String {
        switch self {
        case .camera: loc("Camera")
        case .microphone: loc("Microphone")
        case .contacts: loc("Contacts")
        case .location: loc("Location Services")
        case .fullDiskAccess: loc("Full Disk Access")
        }
    }

    var symbol: String {
        switch self {
        case .camera: "camera"
        case .microphone: "mic"
        case .contacts: "person.crop.circle"
        case .location: "location"
        case .fullDiskAccess: "internaldrive"
        }
    }

    var url: URL? {
        let anchor = switch self {
        case .camera: "Privacy_Camera"
        case .microphone: "Privacy_Microphone"
        case .contacts: "Privacy_Contacts"
        case .location: "Privacy_LocationServices"
        case .fullDiskAccess: "Privacy_AllFiles"
        }
        return URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?" + anchor)
    }
}
