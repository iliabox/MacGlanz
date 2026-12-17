// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

/// The agent's menu bar glyph (owner decision, 2026-12-16): the monochrome MacBook mark from
/// `docs/assets/menubar-icon.svg`, bundled as a 512 px PNG and used as a template image so the
/// menu bar tints it (dark in light mode, light in dark mode).
enum MenuBarIcon {
    static func image() -> NSImage? {
        // Xcode (project.yml) builds the agent as an app, with the image in its own resources.
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: "MenuBarIcon", withExtension: "png"),
              let image = NSImage(contentsOf: url)
        else { return nil }
        image.isTemplate = true
        image.size = NSSize(width: 30, height: 18)
        return image
    }
}
