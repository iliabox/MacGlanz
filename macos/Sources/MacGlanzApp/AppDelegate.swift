// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MacGlanzCore
import MacGlanzUI
import SwiftUI

/// Makes `swift run` behave like a bundled app: Dock icon, menu bar, focused window.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private nonisolated(unsafe) var appearanceObservation: NSKeyValueObservation?
    private var aboutWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        if Bundle.main.bundleIdentifier == nil {
            // Bare `swift run` binary has no bundle icon: set the Dock icon ourselves and follow
            // the system appearance. A bundled .app gets its icon from CFBundleIconFile
            // (AppIcon.icns), which the system also restyles for the Dark/Tinted icon styles.
            Self.updateDockIcon()
            appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.new, .initial]) { _, _ in
                Task { @MainActor in AppDelegate.updateDockIcon() }
            }
        }
        NSApp.activate()
        removeFileAndEditMenus()
        retargetAboutItem()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        // KVO on effectiveAppearance does not always fire for the Dock icon; re-assert on activation.
        if Bundle.main.bundleIdentifier == nil {
            Self.updateDockIcon()
        }
    }

    deinit {
        appearanceObservation?.invalidate()
    }

    /// Sets the Dock icon to the variant matching the current system appearance.
    @MainActor private static func updateDockIcon() {
        if let icon = AppIcon.image() {
            NSApp.applicationIconImage = icon
        }
    }

    /// With the menu bar item on, MacGlanz keeps running there when its window closes.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !DefaultsPreferencesStore().showsMenuBarItem
    }

    /// Owner decision: no documents and no text editing, so the system File and Edit menus go away.
    /// Menus are matched by their items' standard actions, so this works in any system language.
    private func removeFileAndEditMenus() {
        guard let mainMenu = NSApp.mainMenu else { return }
        let editActions: Set<Selector> = Set([
            "undo:", "redo:", "cut:", "copy:", "paste:", "delete:", "selectAll:"
        ].map { Selector($0) })
        let fileActions: Set<Selector> = Set([
            "performClose:", "newWindow:", "openDocument:"
        ].map { Selector($0) })
        for (index, item) in mainMenu.items.enumerated().reversed() {
            let actions = Set(item.submenu?.items.compactMap(\.action) ?? [])
            if !actions.isDisjoint(with: editActions) || !actions.isDisjoint(with: fileActions) {
                mainMenu.removeItem(at: index)
            }
        }
    }

    /// The app menu is the one containing Quit; found by its standard action, so this works
    /// in any system language. The stock About panel is replaced with our own (icon, version,
    /// author), and our Help item goes right after it — the standard place for a small app,
    /// no custom Help menu needed.
    private func retargetAboutItem() {
        guard let appMenu = NSApp.mainMenu?.items
            .first(where: { $0.submenu?.items.contains(where: { $0.action == #selector(NSApplication.terminate(_:)) }) ?? false })?
            .submenu,
            let aboutItem = appMenu.items.first(where: { $0.action == #selector(NSApplication.orderFrontStandardAboutPanel(_:)) })
        else { return }
        aboutItem.target = self
        aboutItem.action = #selector(showAboutPanel)
    }

    /// Help is the standard macOS mechanism: the bundled help book (macos/Help/MacGlanz.help),
    /// wired via CFBundleHelpBookFolder in the app bundle's Info.plist, opened by the system
    /// Help menu.

    @objc private func showAboutPanel() {
        NSApp.activate()
        if let aboutWindow {
            aboutWindow.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: AboutView()))
        window.styleMask = [.titled, .closable]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        aboutWindow = window
    }
}
