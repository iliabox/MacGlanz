// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MacGlanzCore
import SwiftUI

/// The custom About panel (SPEC-012): app icon, version and author instead of the
/// stock panel. Opened from the app menu's About item, retargeted in `AppDelegate`.
public struct AboutView: View {
    private let metadata: AppMetadata

    public init(metadata: AppMetadata = .ofRunningApp()) {
        self.metadata = metadata
    }

    public var body: some View {
        VStack(spacing: 10) {
            appIcon
                .padding(.bottom, 6)
            Text(metadata.name)
                .font(.title.bold())
            versionText
                .font(.callout)
            if BuildFlavor.isMAS {
                Text(loc("Mac App Store edition — reduced feature set"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Link(loc("Privacy Policy"), destination: AppMetadata.privacyPolicyURL)
                .font(.callout)
            Link(loc("Source code on GitHub"), destination: metadata.repositoryURL)
                .font(.callout)
            if let supportURL = metadata.supportURL {
                Link(loc("Support the project on Buy Me a Coffee"), destination: supportURL)
                    .font(.callout)
            }
            Text(metadata.copyrightLine)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 8)
            licenseText
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(32)
        .frame(width: 340)
    }

    private var appIcon: some View {
        Group {
            if let icon = AppIcon.image() {
                Image(nsImage: icon)
                    .resizable()
            } else {
                Image(systemName: "sparkles")
                    .font(.system(size: 64, weight: .semibold))
                    .foregroundStyle(.tint)
            }
        }
        .frame(width: 96, height: 96)
    }

    private var licenseText: Text {
        if let license = metadata.licenseLine {
            return Text(String(format: loc("Licensed under %@"), license))
        }
        return Text(loc("Licensed under Apple's Standard EULA. The open-source code is available under GPL-3.0-only."))
    }

    private var versionText: some View {
        Group {
            if let build = metadata.build, build != metadata.version {
                Text(String(format: loc("Version %@ (Build %@)"), metadata.version, build))
            } else {
                Text(String(format: loc("Version %@"), metadata.version))
            }
        }
    }
}
