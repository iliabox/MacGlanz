// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// App menu commands (REQ-UI-10).
public struct MacGlanzCommands: Commands {
    private let model: AppModel

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some Commands {
        SidebarCommands()
        CommandGroup(after: .singleWindowList) {
            ForEach(AppSection.visible()) { section in
                Button(section.title) { model.navigation.select(section) }
                    .keyboardShortcut(KeyEquivalent(section.commandShortcut), modifiers: .command)
            }
        }
        CommandMenu(loc("Scan")) {
            Button(loc("Run Smart Scan")) {
                model.smartScan.startScan()
            }
            .keyboardShortcut("r", modifiers: .command)
            Button(loc("Stop Scan")) {
                model.smartScan.stopScan()
            }
            .keyboardShortcut(".", modifiers: .command)
            .disabled(!model.session.isScanning)
        }
    }
}
