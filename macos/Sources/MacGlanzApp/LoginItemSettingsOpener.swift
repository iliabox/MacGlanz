// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MacGlanzCore

/// Opens System Settings → General → Login Items; MacGlanz itself changes nothing (REQ-APP-05).
struct LoginItemSettingsOpener: LoginItemSettingsOpening {
    func openLoginItemSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }
}
