// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MacGlanzCore

/// The general pasteboard, for commands the person runs in Terminal themselves.
struct Pasteboard: ClipboardWriting {
    func copy(_ text: String) {
        Task { @MainActor in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }
}
