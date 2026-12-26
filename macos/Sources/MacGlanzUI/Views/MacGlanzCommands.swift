// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// App menu commands (REQ-UI-10).
public struct MacGlanzCommands: Commands {
    private let model: AppModel
    private let showAbout: () -> Void

    public init(model: AppModel, showAbout: @escaping () -> Void) {
        self.model = model
        self.showAbout = showAbout
    }

    public var body: some Commands {
        // Replaced here, not in AppKit: SwiftUI rebuilds the menu and would bring its own item back.
        CommandGroup(replacing: .appInfo) {
            Button(loc("About \(BuildFlavor.appName)"), action: showAbout)
        }
        CommandGroup(after: .help) {
            Link(loc("Privacy Policy"), destination: AppMetadata.privacyPolicyURL)
        }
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
