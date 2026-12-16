// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

/// The agent's menu bar glyph (owner decision, 2026-12-16): the monochrome MacBook mark from
/// `docs/assets/menubar-icon.svg`, bundled as a 512 px PNG and used as a template image so the
/// menu bar tints it (dark in light mode, light in dark mode).
enum MenuBarIcon {
    static func image() -> NSImage? {
        guard let url = Bundle.module.url(forResource: "MenuBarIcon", withExtension: "png"),
              let image = NSImage(contentsOf: url)
        else { return nil }
        image.isTemplate = true
        image.size = NSSize(width: 30, height: 18)
        return image
    }
}
