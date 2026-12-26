// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MacGlanzClean
import MacGlanzCore
import MacGlanzRuntime
import MacGlanzScan
import MacGlanzSystem
import MacGlanzUI
import SwiftUI

/// Composition root (docs/05 §3): the only place that builds the object graph.
@main
struct MacGlanzApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = CompositionRoot.makeModel()

    var body: some Scene {
        WindowGroup("MacGlanz", id: "main") {
            RootView()
                .appModels(model)
                .task { model.agentRequests.startAgentApprovalWatcher() }
        }
        .defaultSize(width: 980, height: 640)
        .windowResizability(.contentMinSize)
        .commands {
            MacGlanzCommands(model: model, showAbout: { appDelegate.showAboutPanel() })
        }

        Settings {
            SettingsView()
                .appModels(model)
        }

        // SPEC-010, owner decision 4A: part of MacGlanz, shown only when turned on in Settings.
        MenuBarExtra(
            isInserted: Binding(
                get: { EditionFeatures().hasMenuBarItem && model.settings.showsMenuBarItem },
                set: { model.settings.setShowsMenuBarItem($0) }
            )
        ) {
            MenuBarContent(showMainWindow: { MenuBarActions.showMainWindow() }, quitApp: { NSApp.terminate(nil) })
                .appModels(model)
        } label: {
            if let icon = AppIcon.menuBarImage() {
                Image(nsImage: icon)
                    .accessibilityLabel("MacGlanz")
            } else {
                Image(systemName: "sparkles")
                    .accessibilityLabel("MacGlanz")
            }
        }
        .menuBarExtraStyle(.window)
    }
}

/// What the menu bar item needs from AppKit.
@MainActor
enum MenuBarActions {
    /// Brings MacGlanz's window to the front; false when there is none, so a new one is opened.
    static func showMainWindow() -> Bool {
        NSApp.activate()
        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") ?? false }) else {
            return false
        }
        window.makeKeyAndOrderFront(nil)
        return true
    }
}
