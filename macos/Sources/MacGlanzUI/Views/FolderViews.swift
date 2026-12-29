// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MacGlanzCore
import SwiftUI

/// The system open panel for one folder; the choice is what grants access in the sandbox.
@MainActor
enum FolderPicker {
    static func choose(for folders: FoldersModel) {
        if let url = pick(message: loc("Choose the folder MacGlanz may look at")) { folders.addFolder(url) }
    }

    static func pick(message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = loc("Choose a folder")
        panel.message = message
        return panel.runModal() == .OK ? panel.url : nil
    }
}

/// App Store edition, before any folder is chosen (SPEC-023 REQ-MAS-07).
struct FolderWelcomeView: View {
    @Environment(FoldersModel.self) private var folders

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "folder.badge.plus")
                .font(.system(size: 44))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(loc("MacGlanz only looks at folders you choose. You can remove a folder at any time in Settings."))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Button(loc("Choose a folder")) { FolderPicker.choose(for: folders) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }
}

/// Settings → Folders (SPEC-023 REQ-MAS-05/06).
struct FolderSettingsSection: View {
    @Environment(FoldersModel.self) private var folders

    var body: some View {
        Section(loc("Folders")) {
            ForEach(folders.folderRows) { row in
                HStack {
                    VStack(alignment: .leading) {
                        Text(row.name)
                        Text(row.path ?? loc("Folder moved or deleted — choose it again"))
                            .font(.caption)
                            .foregroundStyle(row.needsAttention ? .red : .secondary)
                    }
                    Spacer()
                    Button(loc("Remove")) { folders.removeFolder(row.id) }
                }
            }
            Button(loc("Add Folder…")) { FolderPicker.choose(for: folders) }
        }
    }
}
