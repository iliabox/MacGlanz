// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

/// The system open panel for one folder; the choice is what grants access in the sandbox.
@MainActor
enum FolderPicker {
    static func choose(for model: AppModel) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = loc("Choose a folder")
        panel.message = loc("Choose the folder MacGlanz may look at")
        if panel.runModal() == .OK, let url = panel.url { model.folders.addFolder(url) }
    }
}

/// App Store edition, before any folder is chosen (SPEC-023 REQ-MAS-07).
struct FolderWelcomeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "folder.badge.plus")
                .font(.system(size: 44))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(loc("MacGlanz only looks at folders you choose. You can remove a folder at any time in Settings."))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Button(loc("Choose a folder")) { FolderPicker.choose(for: model) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }
}

/// Settings → Folders (SPEC-023 REQ-MAS-05/06).
struct FolderSettingsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section(loc("Folders")) {
            ForEach(model.folders.folderRows) { row in
                HStack {
                    VStack(alignment: .leading) {
                        Text(row.name)
                        Text(row.path ?? loc("Folder moved or deleted — choose it again"))
                            .font(.caption)
                            .foregroundStyle(row.needsAttention ? .red : .secondary)
                    }
                    Spacer()
                    Button(loc("Remove")) { model.folders.removeFolder(row.id) }
                }
            }
            Button(loc("Add Folder…")) { FolderPicker.choose(for: model) }
        }
    }
}
