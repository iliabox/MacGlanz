// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MacGlanzCore
import MacGlanzSystem

/// The person's own regular apps (those in the Dock), MacGlanz itself left out. Quitting asks the
/// app to quit the normal way, like ⌘Q, so it can ask to save; it never forces (owner decision 2A).
struct WorkspaceRegularApps: RegularAppListing, AppQuitting {
    func regularApps() -> [Int32: String] {
        let own = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != own
        }
        return Dictionary(apps.map { ($0.processIdentifier, $0.localizedName ?? "\($0.processIdentifier)") }) { first, _ in first }
    }

    func quit(processID: Int32) {
        guard processID != ProcessInfo.processInfo.processIdentifier,
              let app = NSRunningApplication(processIdentifier: processID), app.activationPolicy == .regular
        else { return }
        app.terminate()
    }
}

/// Opens an app so it can update itself; MacGlanz installs nothing (SPEC-007, owner decision 5A).
struct WorkspaceAppOpener: AppOpening {
    @MainActor
    func openApp(at url: URL) {
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
