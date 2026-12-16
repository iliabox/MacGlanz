// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MacGlanzCore

/// Starts a new MacGlanz and quits this one, so a language picked in Settings applies.
/// A bundled app reopens through Launch Services; `swift run` starts its executable again.
struct ProcessRelauncher: AppRelaunching {
    @MainActor
    func relaunch() {
        let bundle = Bundle.main.bundleURL
        if bundle.pathExtension == "app" {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.createsNewApplicationInstance = true
            NSWorkspace.shared.openApplication(at: bundle, configuration: configuration) { _, error in
                guard error == nil else { return }
                Task { @MainActor in NSApp.terminate(nil) }
            }
            return
        }
        guard let executable = Bundle.main.executableURL else { return }
        let process = Process()
        process.executableURL = executable
        process.arguments = Array(CommandLine.arguments.dropFirst())
        do {
            try process.run()
            NSApp.terminate(nil)
        } catch {
            // Nothing quits if the new copy could not start; the language applies at the next launch.
        }
    }
}
