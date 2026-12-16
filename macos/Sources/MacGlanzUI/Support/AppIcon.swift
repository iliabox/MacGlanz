// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

/// The MacGlanz branding images (owner decision, 2026-12-16): a MacBook with an azure screen gleam on
/// a squircle — pearl white for light mode, deep obsidian for dark mode — plus a monochrome menu bar
/// glyph. Sources: `docs/assets/app-icon-light.svg`, `app-icon-dark.svg`, `menubar-icon.svg`.
/// The packaged .app ships `macos/AppIcon.icns` as CFBundleIconFile, so the system renders and restyles
/// the Dock icon itself (macOS 26 Dark/Tinted icon styles). A bare `swift run` binary has no bundle icon,
/// so `AppDelegate` falls back to these PNG resources and swaps them with the system appearance;
/// the About panel reads the same PNG via `AppIcon.image()`.
public enum AppIcon {
    /// The bundled icon for the current system appearance, or nil if the resource is missing.
    @MainActor public static func image() -> NSImage? {
        image(dark: isDarkAppearance)
    }

    /// The bundled icon variant for the given appearance, or nil if the resource is missing.
    public static func image(dark: Bool) -> NSImage? {
        let name = dark ? "AppIconDark" : "AppIconLight"
        guard let url = Bundle.module.url(forResource: name, withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }

    /// The monochrome menu bar glyph as a template image (tinted by the menu bar), or nil.
    /// Natural size 30 × 18 pt (60 × 36 px @2x) — the standard menu bar icon height.
    public static func menuBarImage() -> NSImage? {
        guard let url = Bundle.module.url(forResource: "MenuBarIcon", withExtension: "png"),
              let image = NSImage(contentsOf: url)
        else { return nil }
        image.isTemplate = true
        image.size = NSSize(width: 30, height: 18)
        return image
    }

    @MainActor private static var isDarkAppearance: Bool {
        NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
}
